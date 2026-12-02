--[[
    EpicDamageMeter - Config
    Settings panel, dropdowns, sliders, profile management.
]]

local ADDON_NAME, EDM = ...

EDM.Config = {}
local Config = EDM.Config
local LSM = LibStub("LibSharedMedia-3.0")
local C = EDM.Constants
local Skins = EDM.Skins
local ICON_PATH = "Interface\\AddOns\\EpicDamageMeter\\Textures\\"

-- Localization lookup: returns translated string from EpicDamageMeter_Locale,
-- or the key itself as fallback so untranslated entries stay readable English.
-- Resolved at call time so language switches via EpicDamageMeter_ApplyLocale
-- take effect on the next time a string is looked up (i.e. next tab build).
local function L(key)
    local tbl = _G.EpicDamageMeter_Locale
    if tbl then
        local v = tbl[key]
        if v then return v end
    end
    return key
end

-- Discover additional WoW fonts at runtime by scanning Blizzard font objects
-- This ensures we only register fonts that actually exist in this WoW version
do
    local function GetPath(fontObj)
        if not fontObj or not fontObj.GetFont then return nil end
        local ok, path = pcall(fontObj.GetFont, fontObj)
        if ok and path and path ~= "" then return path end
        return nil
    end

    -- Collect unique font paths from all known Blizzard font objects
    local discovered = {}  -- path -> friendly name
    local known = {}       -- track paths already in LSM

    -- Already registered by LSM lib
    local lsmFonts = LSM:HashTable("font")
    if lsmFonts then
        for _, path in pairs(lsmFonts) do
            known[path:lower()] = true
        end
    end

    -- Font objects to scan: {global name, friendly display name}
    local fontObjectNames = {
        {"SystemFont_NamePlate",        "Nameplate"},
        {"SystemFont_NamePlateLarge",   "Nameplate Bold"},
        {"SystemFont_Shadow_Med1",      "Arial Narrow"},
        {"SystemFont_Small",            "System Small"},
        {"SystemFont_Tiny",             "System Tiny"},
        {"SystemFont_Large",            "System Large"},
        {"QuestFont_Large",             "Quest"},
        {"NumberFont_Outline_Huge",     "Skurri"},
        {"NumberFont_Outline_Large",    "Number Large"},
        {"NumberFont_GameNormal",       "Number Normal"},
        {"FriendsFont_Normal",          "Friends"},
        {"SubZoneTextFont",             "SubZone"},
        {"ChatFontNormal",              "Chat"},
        {"GameTooltipText",             "Tooltip"},
    }

    for _, entry in ipairs(fontObjectNames) do
        local globalName, friendlyName = entry[1], entry[2]
        local obj = _G[globalName]
        if obj then
            local path = GetPath(obj)
            if path and not known[path:lower()] and not discovered[path:lower()] then
                discovered[path:lower()] = {name = friendlyName, path = path}
            end
        end
    end

    -- Register discovered fonts
    for _, info in pairs(discovered) do
        LSM:Register("font", info.name, info.path)
    end
end

-- Build font dropdown options dynamically from all registered LSM fonts.
-- Only includes fonts that render Cyrillic glyphs AND Latin special characters (äöüéèàñß).
-- Width-ratio heuristic: real glyphs produce distinct widths; notdef-box fallbacks are uniform.
local _validatedFonts = nil  -- cache after first call
local _fontTestFS = nil      -- reusable test FontString (created once, never leaked)
local function GetFontOptions()
    if _validatedFonts then return _validatedFonts end

    local fonts = LSM:List("font")
    local options = {}

    -- Reuse a single test FontString across calls
    if not _fontTestFS then
        _fontTestFS = UIParent:CreateFontString(nil, "BACKGROUND")
        _fontTestFS:SetPoint("TOP", UIParent, "BOTTOM", 0, -200) -- off-screen
        _fontTestFS:Hide()
    end

    -- Tests whether a font renders Cyrillic glyphs AND Latin special characters
    -- (äöüéèàñß etc.) instead of falling back to notdef boxes.
    -- Width-ratio heuristic: real glyphs have distinct widths; notdef boxes are uniform.
    local function fontIsFullyRenderable(path)
        local ok = pcall(_fontTestFS.SetFont, _fontTestFS, path, 16, "")
        if not ok then return false end
        -- Latin baseline (thin char)
        _fontTestFS:SetText("IIIIIIIIII")
        local wLatin = _fontTestFS:GetStringWidth() or 0
        if wLatin <= 0 then _fontTestFS:SetText("") return false end
        -- Cyrillic test (wide char "Ж" — ~2x the width of "I" in real Cyrillic fonts)
        _fontTestFS:SetText("ЖЖЖЖЖЖЖЖЖЖ")
        local wCyril = _fontTestFS:GetStringWidth() or 0
        if wCyril <= 0 then _fontTestFS:SetText("") return false end
        -- Special character test: accented/extended Latin (äöüéèñß)
        -- These chars have distinct widths in fonts with proper coverage;
        -- notdef fallback renders them all at the same box width as "I".
        _fontTestFS:SetText("äöüéèàñß")
        local wSpecial = _fontTestFS:GetStringWidth() or 0
        _fontTestFS:SetText("")
        if wSpecial <= 0 then return false end
        -- Cyrillic: Ж must be ≥ 1.5× wider than I (notdef boxes ~1.0)
        if (wCyril / wLatin) < 1.5 then return false end
        -- Special chars: combined string of 8 mixed-width chars must differ
        -- meaningfully from 8× uniform "I" — ratio not near 1.0
        -- (real accented glyphs are wider/narrower than I; notdef boxes match exactly)
        local wLatinEight = wLatin * 0.8  -- 8 I's baseline (10 I's × 0.8)
        if wLatinEight > 0 and math.abs(wSpecial / wLatinEight - 1.0) < 0.05 then return false end
        return true
    end

    if fonts then
        for _, name in ipairs(fonts) do
            local path = LSM:Fetch("font", name)
            if path and fontIsFullyRenderable(path) then
                options[name] = name
            end
        end
    end

    -- Always keep currently-saved fonts visible in the dropdown even if they
    -- don't pass the glyph filter, so users see what's active and can change it.
    -- Mark them with a hint so the user understands.
    local function ensureCurrent(name)
        if name and name ~= "" and not options[name] then
            options[name] = name .. " |cffaa6666(missing glyphs)|r"
        end
    end
    if EDM and EDM.db and EDM.db.profile then
        local p = EDM.db.profile
        if p.bars then ensureCurrent(p.bars.font) end
        if p.titleBar then ensureCurrent(p.titleBar.font) end
    end

    -- Safety net: if every font got filtered out (e.g. unusual client), fall back
    -- to the unfiltered list so the dropdown is never empty.
    if not next(options) and fonts then
        for _, name in ipairs(fonts) do
            local path = LSM:Fetch("font", name)
            if path then
                local ok = pcall(_fontTestFS.SetFont, _fontTestFS, path, 12, "")
                if ok then
                    _fontTestFS:SetText("Test123")
                    local w = _fontTestFS:GetStringWidth()
                    if w and w > 0 then options[name] = name end
                    _fontTestFS:SetText("")
                end
            end
        end
        if not options["Friz Quadrata TT"] then options["Friz Quadrata TT"] = "Friz Quadrata TT" end
    end

    _validatedFonts = options
    return options
end

-- The settings live in our own panel; nothing here registers an options
-- table any more.
function Config:Register()
    self.registered = true

    if Settings and Settings.RegisterCanvasLayoutCategory then
        local panel = CreateFrame("Frame")
        panel.name = "EpicDamageMeter"
        local btn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        btn:SetSize(200, 30)
        btn:SetPoint("CENTER", 0, 20)
        btn:SetText("Open EpicDamageMeter Settings")
        btn:SetScript("OnClick", function()
            if SettingsPanel then SettingsPanel:Hide() end
            C_Timer.After(0.05, function() Config:ShowQuickPanel() end)
        end)
        local info = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        info:SetPoint("TOP", 0, -20)
        info:SetText(C.Wordmark())
        local sub = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        sub:SetPoint("TOP", info, "BOTTOM", 0, -8)
        sub:SetText("Click the button below to open the settings panel.")
        local category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
        category.ID = panel.name
        Settings.RegisterAddOnCategory(category)
    end
end

function Config:Open() self:ShowQuickPanel() end
function Config:Close() if self.quickPanel then self.quickPanel:Hide() end end

-- Reload UI confirmation popup (used for font changes that require reload)
StaticPopupDialogs["EDM_FONT_RELOAD"] = {
    text = L("Font changed.\nA UI reload is required to apply the new font.\n\nReload now?"),
    button1 = L("Reload"),
    button2 = L("Later"),
    OnAccept = function() ReloadUI() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

StaticPopupDialogs["EDM_PROFILE_ERROR"] = {
    text = "%s",
    button1 = "OK",
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- Panel layout — v5: Switchable Light / Dark theme.
-- Tables are mutated in-place by ApplyTheme() so closures see updated values.
local SIDEBAR_WIDTH = 190
local PANEL_WIDTH = 880
local PANEL_HEIGHT = 660

-- ── Core palette (mutated in-place by ApplyTheme) ──
local ACCENT = {r = 0.22, g = 0.55, b = 0.88}
local ACCENT_HOT = {r = 0.28, g = 0.62, b = 0.95}
local ACCENT_DIM = {r = 0.16, g = 0.42, b = 0.72}
local TOGGLE_ON = {r = 0.20, g = 0.78, b = 0.35}
local TOGGLE_ON_HOT = {r = 0.26, g = 0.86, b = 0.42}
local SLIDER_THUMB = {r = 0.22, g = 0.55, b = 0.88}  -- follows ACCENT
local BG_DARK = {0.82, 0.84, 0.87, 0.78}
local BG_SIDEBAR = {0.78, 0.80, 0.84, 0.82}
local BG_CONTENT = {0.88, 0.90, 0.92, 0.72}
local BG_ROW = {0, 0, 0, 0}
local BG_ROW_ALT = {0, 0, 0, 0}
local BG_ROW_HOVER = {0, 0, 0, 0.06}
local BG_CARD = {0.96, 0.96, 0.97, 0.60}
local BG_CARD_BORDER = {0.70, 0.70, 0.74, 0.40}
local TEXT_PRIMARY = {0.12, 0.13, 0.16}
local TEXT_SECONDARY = {0.44, 0.45, 0.50}
local TEXT_DIM = {0.58, 0.58, 0.62}

-- ── Extended palette for inline colors (mutated in-place) ──
local TITLEBAR_BG       = {0.86, 0.88, 0.91, 0.85}
local BORDER_MAIN       = {0.68, 0.70, 0.74, 0.40}
local DIVIDER           = {0.72, 0.73, 0.76, 0.22}
local DIVIDER_MED       = {0.72, 0.73, 0.76, 0.40}
local DIVIDER_STRONG    = {0.72, 0.73, 0.76, 0.60}
local SIDEBAR_DIVIDER   = {0.70, 0.72, 0.76, 0.50}
local ICON_DIM          = {0.45, 0.47, 0.52, 0.80}
local TOGGLE_OFF_TRACK  = {0.76, 0.77, 0.80, 0.60}
local TOGGLE_OFF_BORDER = {0.72, 0.73, 0.76, 0.40}
local DROPDOWN_FILL     = {0.96, 0.96, 0.97, 0.65}
local DROPDOWN_MENU_BG  = {0.92, 0.93, 0.95, 0.90}
local DROPDOWN_BORDER   = {0.74, 0.75, 0.78, 0.40}
local SLIDER_TRACK      = {0.74, 0.75, 0.78, 0.50}
local CRUMB_COLOR       = {0.60, 0.62, 0.66, 0.50}
local NAV_HOVER_BG      = {0, 0, 0, 0.06}
local NAV_HOVER_ICON    = {0.25, 0.28, 0.35, 1}
local NAV_HOVER_TEXT    = {0.20, 0.22, 0.28, 1}
local MENU_HIGHLIGHT    = {0, 0, 0, 0.08}
local SELECTED_CARD     = {0.88, 0.92, 0.98, 0.55}
local HOVERED_CARD      = {0.92, 0.93, 0.95, 0.45}
local INPUT_BG          = {0.97, 0.97, 0.98, 0.45}
local CHANGELOG_TEXT    = {0.30, 0.31, 0.36, 1}
local DROPDOWN_HOVER    = {0.92, 0.93, 0.95, 0.65}
local SHADOW_GRADIENT   = {0, 0, 0, 0.12}
local SHEEN_COLOR       = {1, 1, 1, 0.50}
local LOGO_BORDER       = {0.60, 0.62, 0.68, 0.40}
local SIDEBAR_SEP       = {0.68, 0.70, 0.74, 0.30}

-- ── Theme definitions ──
local THEMES = {
    -- "Nova": the default. Dark glass in the meter's own look -- rounded
    -- panel with a soft shadow, pill controls, round knobs -- in the app
    -- icon's violet-blue. Surfaces are translucent white over the glass
    -- rather than solid greys, so the panel reads as one pane. The shapes
    -- are drawn by UI/ConfigNova.lua; this table only holds the colours.
    nova = {
        ACCENT = {0.45, 0.52, 1.00}, ACCENT_HOT = {0.58, 0.64, 1.00}, ACCENT_DIM = {0.32, 0.38, 0.80},
        TOGGLE_ON = {0.45, 0.52, 1.00}, TOGGLE_ON_HOT = {0.58, 0.64, 1.00},
        SLIDER_THUMB = {0.58, 0.64, 1.00},
        -- BG_SIDEBAR stays clear on the panel (its square corner would poke
        -- past the rounded glass) but keeps a dark RGB: the setup wizard
        -- paints its progress track and bottom bar from it at 75% alpha.
        BG_DARK = {0.050, 0.056, 0.078, 0.96}, BG_SIDEBAR = {0.085, 0.092, 0.120, 0},
        BG_CONTENT = {0, 0, 0, 0},
        BG_ROW = {0, 0, 0, 0}, BG_ROW_ALT = {0, 0, 0, 0}, BG_ROW_HOVER = {1, 1, 1, 0.035},
        -- Real colours, not white-at-low-alpha: cards across the Debug,
        -- Broadcaster, Profiles and Credits tabs and the wizard take only
        -- the RGB of these and set their own alpha, up to fully opaque.
        BG_CARD = {0.110, 0.120, 0.160, 0.55}, BG_CARD_BORDER = {0.30, 0.33, 0.42, 0.35},
        TEXT_PRIMARY = {0.93, 0.94, 0.97}, TEXT_SECONDARY = {0.60, 0.63, 0.72}, TEXT_DIM = {0.42, 0.45, 0.54},
        TITLEBAR_BG = {0, 0, 0, 0}, BORDER_MAIN = {1, 1, 1, 0.10},
        DIVIDER = {1, 1, 1, 0.05}, DIVIDER_MED = {1, 1, 1, 0.09},
        DIVIDER_STRONG = {1, 1, 1, 0.08}, SIDEBAR_DIVIDER = {1, 1, 1, 0.06},
        ICON_DIM = {0.62, 0.65, 0.74, 0.85},
        TOGGLE_OFF_TRACK = {1, 1, 1, 0.12}, TOGGLE_OFF_BORDER = {0, 0, 0, 0},
        DROPDOWN_FILL = {1, 1, 1, 0.055}, DROPDOWN_MENU_BG = {0.075, 0.082, 0.110, 0.98},
        DROPDOWN_BORDER = {1, 1, 1, 0.08}, SLIDER_TRACK = {1, 1, 1, 0.12},
        CRUMB_COLOR = {1, 1, 1, 0.18},
        NAV_HOVER_BG = {1, 1, 1, 0.05}, NAV_HOVER_ICON = {0.88, 0.90, 0.96, 1},
        NAV_HOVER_TEXT = {0.93, 0.94, 0.97, 1}, MENU_HIGHLIGHT = {0.45, 0.52, 1.00, 0.18},
        SELECTED_CARD = {0.45, 0.52, 1.00, 0.16}, HOVERED_CARD = {1, 1, 1, 0.06},
        INPUT_BG = {1, 1, 1, 0.05}, CHANGELOG_TEXT = {0.74, 0.77, 0.85, 1},
        DROPDOWN_HOVER = {1, 1, 1, 0.09},
        SHADOW_GRADIENT = {0, 0, 0, 0}, SHEEN_COLOR = {1, 1, 1, 0},
        LOGO_BORDER = {0, 0, 0, 0}, SIDEBAR_SEP = {1, 1, 1, 0.07},
    },
    light = {
        ACCENT = {0.22, 0.55, 0.88}, ACCENT_HOT = {0.28, 0.62, 0.95}, ACCENT_DIM = {0.16, 0.42, 0.72},
        TOGGLE_ON = {0.20, 0.78, 0.35}, TOGGLE_ON_HOT = {0.26, 0.86, 0.42},
        SLIDER_THUMB = {0.22, 0.55, 0.88},
        BG_DARK = {0.82, 0.84, 0.87, 0.78}, BG_SIDEBAR = {0.78, 0.80, 0.84, 0.82},
        BG_CONTENT = {0.88, 0.90, 0.92, 0.72},
        BG_ROW = {0, 0, 0, 0}, BG_ROW_ALT = {0, 0, 0, 0}, BG_ROW_HOVER = {0, 0, 0, 0.06},
        BG_CARD = {0.96, 0.96, 0.97, 0.60}, BG_CARD_BORDER = {0.70, 0.70, 0.74, 0.40},
        TEXT_PRIMARY = {0.12, 0.13, 0.16}, TEXT_SECONDARY = {0.44, 0.45, 0.50}, TEXT_DIM = {0.58, 0.58, 0.62},
        TITLEBAR_BG = {0.86, 0.88, 0.91, 0.85}, BORDER_MAIN = {0.68, 0.70, 0.74, 0.40},
        DIVIDER = {0.72, 0.73, 0.76, 0.22}, DIVIDER_MED = {0.72, 0.73, 0.76, 0.40},
        DIVIDER_STRONG = {0.72, 0.73, 0.76, 0.60}, SIDEBAR_DIVIDER = {0.70, 0.72, 0.76, 0.50},
        ICON_DIM = {0.45, 0.47, 0.52, 0.80},
        TOGGLE_OFF_TRACK = {0.76, 0.77, 0.80, 0.60}, TOGGLE_OFF_BORDER = {0.72, 0.73, 0.76, 0.40},
        DROPDOWN_FILL = {0.96, 0.96, 0.97, 0.65}, DROPDOWN_MENU_BG = {0.92, 0.93, 0.95, 0.90},
        DROPDOWN_BORDER = {0.74, 0.75, 0.78, 0.40}, SLIDER_TRACK = {0.74, 0.75, 0.78, 0.50},
        CRUMB_COLOR = {0.60, 0.62, 0.66, 0.50},
        NAV_HOVER_BG = {0, 0, 0, 0.06}, NAV_HOVER_ICON = {0.25, 0.28, 0.35, 1},
        NAV_HOVER_TEXT = {0.20, 0.22, 0.28, 1}, MENU_HIGHLIGHT = {0, 0, 0, 0.08},
        SELECTED_CARD = {0.88, 0.92, 0.98, 0.55}, HOVERED_CARD = {0.92, 0.93, 0.95, 0.45},
        INPUT_BG = {0.97, 0.97, 0.98, 0.45}, CHANGELOG_TEXT = {0.30, 0.31, 0.36, 1},
        DROPDOWN_HOVER = {0.92, 0.93, 0.95, 0.65},
        SHADOW_GRADIENT = {0, 0, 0, 0.12}, SHEEN_COLOR = {1, 1, 1, 0.50},
        LOGO_BORDER = {0.60, 0.62, 0.68, 0.40}, SIDEBAR_SEP = {0.68, 0.70, 0.74, 0.30},
    },
    dark = {
        ACCENT = {0.33, 0.61, 0.93}, ACCENT_HOT = {0.40, 0.68, 0.98}, ACCENT_DIM = {0.22, 0.48, 0.78},
        TOGGLE_ON = {0.24, 0.82, 0.40}, TOGGLE_ON_HOT = {0.30, 0.88, 0.46},
        SLIDER_THUMB = {0.33, 0.61, 0.93},
        BG_DARK = {0.12, 0.13, 0.15, 0.92}, BG_SIDEBAR = {0.10, 0.11, 0.13, 0.94},
        BG_CONTENT = {0.14, 0.15, 0.17, 0.88},
        BG_ROW = {0, 0, 0, 0}, BG_ROW_ALT = {0, 0, 0, 0}, BG_ROW_HOVER = {1, 1, 1, 0.05},
        BG_CARD = {0.18, 0.19, 0.22, 0.65}, BG_CARD_BORDER = {0.28, 0.30, 0.34, 0.45},
        TEXT_PRIMARY = {0.88, 0.89, 0.92}, TEXT_SECONDARY = {0.56, 0.58, 0.64}, TEXT_DIM = {0.40, 0.42, 0.46},
        TITLEBAR_BG = {0.10, 0.11, 0.13, 0.92}, BORDER_MAIN = {0.24, 0.26, 0.30, 0.55},
        DIVIDER = {0.30, 0.32, 0.36, 0.25}, DIVIDER_MED = {0.30, 0.32, 0.36, 0.40},
        DIVIDER_STRONG = {0.30, 0.32, 0.36, 0.55}, SIDEBAR_DIVIDER = {0.24, 0.26, 0.30, 0.50},
        ICON_DIM = {0.56, 0.58, 0.64, 0.80},
        TOGGLE_OFF_TRACK = {0.30, 0.32, 0.36, 0.70}, TOGGLE_OFF_BORDER = {0.36, 0.38, 0.42, 0.50},
        DROPDOWN_FILL = {0.20, 0.21, 0.24, 0.70}, DROPDOWN_MENU_BG = {0.16, 0.17, 0.20, 0.96},
        DROPDOWN_BORDER = {0.32, 0.34, 0.38, 0.50}, SLIDER_TRACK = {0.28, 0.30, 0.34, 0.55},
        CRUMB_COLOR = {0.44, 0.46, 0.52, 0.50},
        NAV_HOVER_BG = {1, 1, 1, 0.05}, NAV_HOVER_ICON = {0.78, 0.80, 0.86, 1},
        NAV_HOVER_TEXT = {0.88, 0.89, 0.92, 1}, MENU_HIGHLIGHT = {1, 1, 1, 0.08},
        SELECTED_CARD = {0.16, 0.22, 0.35, 0.55}, HOVERED_CARD = {0.22, 0.24, 0.28, 0.50},
        INPUT_BG = {0.18, 0.19, 0.22, 0.55}, CHANGELOG_TEXT = {0.70, 0.72, 0.76, 1},
        DROPDOWN_HOVER = {0.24, 0.25, 0.28, 0.70},
        SHADOW_GRADIENT = {0, 0, 0, 0.25}, SHEEN_COLOR = {1, 1, 1, 0.08},
        LOGO_BORDER = {0.30, 0.32, 0.38, 0.50}, SIDEBAR_SEP = {0.24, 0.26, 0.30, 0.30},
    },
    -- "Arena" theme: Arena-Core-inspired deep purple palette with bold
    -- saturated accents. Heavy section borders, bright purple/orange
    -- functional buttons, near-black panels.
    arena = {
        ACCENT = {0.62, 0.30, 0.95}, ACCENT_HOT = {0.78, 0.42, 1.00}, ACCENT_DIM = {0.42, 0.18, 0.72},
        TOGGLE_ON = {0.30, 0.85, 0.42}, TOGGLE_ON_HOT = {0.40, 0.95, 0.52},
        SLIDER_THUMB = {0.85, 0.45, 1.00},
        BG_DARK = {0.06, 0.04, 0.10, 0.96}, BG_SIDEBAR = {0.05, 0.03, 0.09, 0.97},
        BG_CONTENT = {0.07, 0.05, 0.11, 0.94},
        BG_ROW = {0, 0, 0, 0}, BG_ROW_ALT = {0, 0, 0, 0}, BG_ROW_HOVER = {0.62, 0.30, 0.95, 0.08},
        BG_CARD = {0.10, 0.06, 0.16, 0.85}, BG_CARD_BORDER = {0.62, 0.30, 0.95, 0.90},
        TEXT_PRIMARY = {0.96, 0.95, 1.00}, TEXT_SECONDARY = {0.70, 0.62, 0.88}, TEXT_DIM = {0.50, 0.42, 0.65},
        TITLEBAR_BG = {0.05, 0.03, 0.10, 0.98}, BORDER_MAIN = {0.62, 0.30, 0.95, 0.70},
        DIVIDER = {0.62, 0.30, 0.95, 0.25}, DIVIDER_MED = {0.62, 0.30, 0.95, 0.40},
        DIVIDER_STRONG = {0.62, 0.30, 0.95, 0.65}, SIDEBAR_DIVIDER = {0.42, 0.20, 0.72, 0.55},
        ICON_DIM = {0.70, 0.60, 0.90, 0.85},
        TOGGLE_OFF_TRACK = {0.18, 0.12, 0.28, 0.75}, TOGGLE_OFF_BORDER = {0.42, 0.30, 0.65, 0.65},
        DROPDOWN_FILL = {0.10, 0.06, 0.16, 0.85}, DROPDOWN_MENU_BG = {0.08, 0.05, 0.14, 0.97},
        DROPDOWN_BORDER = {0.62, 0.30, 0.95, 0.70}, SLIDER_TRACK = {0.20, 0.12, 0.30, 0.70},
        CRUMB_COLOR = {0.62, 0.42, 0.85, 0.60},
        NAV_HOVER_BG = {0.62, 0.30, 0.95, 0.12}, NAV_HOVER_ICON = {1.00, 0.90, 0.40, 1},
        NAV_HOVER_TEXT = {1.00, 0.90, 0.40, 1}, MENU_HIGHLIGHT = {0.62, 0.30, 0.95, 0.15},
        SELECTED_CARD = {0.62, 0.30, 0.95, 0.20}, HOVERED_CARD = {0.62, 0.30, 0.95, 0.10},
        INPUT_BG = {0.10, 0.06, 0.16, 0.80}, CHANGELOG_TEXT = {0.85, 0.78, 0.95, 1},
        DROPDOWN_HOVER = {0.62, 0.30, 0.95, 0.20},
        SHADOW_GRADIENT = {0, 0, 0, 0.40}, SHEEN_COLOR = {0.85, 0.55, 1.00, 0.15},
        LOGO_BORDER = {0.62, 0.30, 0.95, 0.85}, SIDEBAR_SEP = {0.42, 0.20, 0.72, 0.40},
    },
}

-- Mutate all palette tables in-place so existing closures pick up new values.
local function ApplyTheme()
    local name = (EDM.db and EDM.db.profile and EDM.db.profile.settingsTheme) or "nova"
    local t = THEMES[name] or THEMES.nova

    -- {r,g,b} tables
    local function applyRGB(tbl, src) tbl.r, tbl.g, tbl.b = src[1], src[2], src[3] end
    applyRGB(ACCENT, t.ACCENT); applyRGB(ACCENT_HOT, t.ACCENT_HOT); applyRGB(ACCENT_DIM, t.ACCENT_DIM)
    applyRGB(TOGGLE_ON, t.TOGGLE_ON); applyRGB(TOGGLE_ON_HOT, t.TOGGLE_ON_HOT)
    applyRGB(SLIDER_THUMB, t.SLIDER_THUMB)

    -- {r,g,b,a} / {r,g,b} tables (indexed)
    local function applyArr(tbl, src)
        for i = 1, #src do tbl[i] = src[i] end
        -- Trim if old had more entries (e.g. 4→3 alpha drop)
        for i = #src + 1, #tbl do tbl[i] = nil end
    end
    applyArr(BG_DARK, t.BG_DARK); applyArr(BG_SIDEBAR, t.BG_SIDEBAR); applyArr(BG_CONTENT, t.BG_CONTENT)
    applyArr(BG_ROW, t.BG_ROW); applyArr(BG_ROW_ALT, t.BG_ROW_ALT); applyArr(BG_ROW_HOVER, t.BG_ROW_HOVER)
    applyArr(BG_CARD, t.BG_CARD); applyArr(BG_CARD_BORDER, t.BG_CARD_BORDER)
    applyArr(TEXT_PRIMARY, t.TEXT_PRIMARY); applyArr(TEXT_SECONDARY, t.TEXT_SECONDARY); applyArr(TEXT_DIM, t.TEXT_DIM)
    applyArr(TITLEBAR_BG, t.TITLEBAR_BG); applyArr(BORDER_MAIN, t.BORDER_MAIN)
    applyArr(DIVIDER, t.DIVIDER); applyArr(DIVIDER_MED, t.DIVIDER_MED); applyArr(DIVIDER_STRONG, t.DIVIDER_STRONG)
    applyArr(SIDEBAR_DIVIDER, t.SIDEBAR_DIVIDER); applyArr(ICON_DIM, t.ICON_DIM)
    applyArr(TOGGLE_OFF_TRACK, t.TOGGLE_OFF_TRACK); applyArr(TOGGLE_OFF_BORDER, t.TOGGLE_OFF_BORDER)
    applyArr(DROPDOWN_FILL, t.DROPDOWN_FILL); applyArr(DROPDOWN_MENU_BG, t.DROPDOWN_MENU_BG)
    applyArr(DROPDOWN_BORDER, t.DROPDOWN_BORDER); applyArr(SLIDER_TRACK, t.SLIDER_TRACK)
    applyArr(CRUMB_COLOR, t.CRUMB_COLOR)
    applyArr(NAV_HOVER_BG, t.NAV_HOVER_BG); applyArr(NAV_HOVER_ICON, t.NAV_HOVER_ICON)
    applyArr(NAV_HOVER_TEXT, t.NAV_HOVER_TEXT); applyArr(MENU_HIGHLIGHT, t.MENU_HIGHLIGHT)
    applyArr(SELECTED_CARD, t.SELECTED_CARD); applyArr(HOVERED_CARD, t.HOVERED_CARD)
    applyArr(INPUT_BG, t.INPUT_BG); applyArr(CHANGELOG_TEXT, t.CHANGELOG_TEXT)
    applyArr(DROPDOWN_HOVER, t.DROPDOWN_HOVER)
    applyArr(SHADOW_GRADIENT, t.SHADOW_GRADIENT); applyArr(SHEEN_COLOR, t.SHEEN_COLOR)
    applyArr(LOGO_BORDER, t.LOGO_BORDER); applyArr(SIDEBAR_SEP, t.SIDEBAR_SEP)
end
Config._ApplyTheme = ApplyTheme

-- The palette tables for UI/ConfigNova.lua. They are mutated in place by
-- ApplyTheme, so these references always hold the current theme's values.
Config._palette = {
    ACCENT = ACCENT, ACCENT_HOT = ACCENT_HOT, TOGGLE_ON = TOGGLE_ON,
    SLIDER_THUMB = SLIDER_THUMB, BG_CARD = BG_CARD, BG_ROW_HOVER = BG_ROW_HOVER,
    TEXT_PRIMARY = TEXT_PRIMARY, TEXT_SECONDARY = TEXT_SECONDARY, TEXT_DIM = TEXT_DIM,
    TOGGLE_OFF_TRACK = TOGGLE_OFF_TRACK, DROPDOWN_FILL = DROPDOWN_FILL,
    DROPDOWN_HOVER = DROPDOWN_HOVER, NAV_HOVER_BG = NAV_HOVER_BG, ICON_DIM = ICON_DIM,
    SLIDER_TRACK = SLIDER_TRACK,
}

-- Visual pass from UI/ConfigNova.lua, if it is loaded. It only restyles what
-- the builders made; a failure inside it is caught there and leaves the
-- control exactly as built, working.
local function Style(kind, obj)
    if Config._Style then Config:_Style(kind, obj) end
end

-- The dialog's font: the addon's default font for the active language
-- (Locales/_FontMap.lua -- Liberation Sans Bold for Latin and Cyrillic, the
-- game font where that cannot serve). It was a fixed Friz Quadrata before,
-- which also left Cyrillic as boxes when the addon language was Russian.
local FONT = (EDM.GetLocaleFont and EDM.GetLocaleFont()) or "Fonts\\FRIZQT__.TTF"

-- Font helper: delegates to Utils.SafeSetFont (Classic/TBC resilience)
local SF = function(fs, path, size, flags)
    local U = EDM.Utils
    if U and U.SafeSetFont then
        U.SafeSetFont(fs, path, size, flags)
    elseif fs then
        pcall(fs.SetFont, fs, path, size, flags)
    end
end

-- ── Selectable preview cards ──────────────────────────────────────────
-- Used by the setup wizard AND by the Appearance panel's skin picker. These
-- were locals inside the wizard, which is why the settings dialog fell back
-- to a plain dropdown listing 31 skin names with no preview at all.
local function StyleCard(card, selected, hovered)
    if selected then
        card:SetBackdropBorderColor(ACCENT.r, ACCENT.g, ACCENT.b, 0.55)
        card.fill:SetVertexColor(unpack(SELECTED_CARD))
        if card.halo then card.halo:SetVertexColor(0, 0, 0, 0) end
        if card.sheen then card.sheen:SetVertexColor(1, 1, 1, 0) end
        if card.stripe then card.stripe:SetVertexColor(ACCENT.r, ACCENT.g, ACCENT.b, 1); card.stripe:SetAlpha(1) end
        card.label:SetTextColor(unpack(TEXT_PRIMARY))
        card.check:SetText("|cff2288cc+|r")
    elseif hovered then
        card:SetBackdropBorderColor(BG_CARD_BORDER[1], BG_CARD_BORDER[2], BG_CARD_BORDER[3], 0.80)
        card.fill:SetVertexColor(unpack(HOVERED_CARD))
        if card.halo then card.halo:SetVertexColor(0, 0, 0, 0) end
        if card.sheen then card.sheen:SetVertexColor(1, 1, 1, 0) end
        if card.stripe then card.stripe:SetAlpha(0.40) end
        card.label:SetTextColor(unpack(TEXT_PRIMARY))
        card.check:SetText("")
    else
        card:SetBackdropBorderColor(BG_CARD_BORDER[1], BG_CARD_BORDER[2], BG_CARD_BORDER[3], 0.40)
        card.fill:SetVertexColor(BG_CARD[1], BG_CARD[2], BG_CARD[3], 0.40)
        if card.halo then card.halo:SetVertexColor(0, 0, 0, 0) end
        if card.sheen then card.sheen:SetVertexColor(1, 1, 1, 0) end
        if card.stripe then card.stripe:SetAlpha(0) end
        card.label:SetTextColor(unpack(TEXT_SECONDARY))
        card.check:SetText("")
    end
end

local function MakeSelectCard(parent, w, h, labelText, isSelected, onClick)
    if labelText and labelText ~= "" then labelText = L(labelText) end
    local card = CreateFrame("Button", nil, parent, "BackdropTemplate")
    card:SetSize(w, h)
    card:SetBackdrop({edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})

    card.halo = card:CreateTexture(nil, "BACKGROUND", nil, -1)
    card.halo:SetPoint("TOPLEFT", -5, 4)
    card.halo:SetPoint("BOTTOMRIGHT", 5, -4)
    card.halo:SetTexture("Interface\\Buttons\\WHITE8X8")

    card.fill = card:CreateTexture(nil, "BACKGROUND")
    card.fill:SetPoint("TOPLEFT", 1, -1)
    card.fill:SetPoint("BOTTOMRIGHT", -1, 1)
    card.fill:SetTexture("Interface\\Buttons\\WHITE8X8")

    card.sheen = card:CreateTexture(nil, "ARTWORK")
    card.sheen:SetPoint("TOPLEFT", 1, -1)
    card.sheen:SetPoint("RIGHT", -1, 0)
    card.sheen:SetHeight(math.max(8, math.floor(h * 0.35)))
    card.sheen:SetTexture("Interface\\Buttons\\WHITE8X8")

    card.stripe = card:CreateTexture(nil, "ARTWORK", nil, 1)
    card.stripe:SetWidth(3)
    card.stripe:SetPoint("TOPLEFT", 1, -2)
    card.stripe:SetPoint("BOTTOMLEFT", 1, 2)
    card.stripe:SetTexture("Interface\\Buttons\\WHITE8X8")

    card.label = card:CreateFontString(nil, "OVERLAY")
    SF(card.label, FONT, 9, "")
    card.label:SetPoint("BOTTOM", 0, 5)
    card.label:SetText(labelText)
    card.label:SetShadowOffset(0, 0)
    card.label:SetShadowColor(0, 0, 0, 0)

    card.check = card:CreateFontString(nil, "OVERLAY")
    SF(card.check, FONT, 11, "")
    card.check:SetPoint("TOPRIGHT", -4, -3)

    card._selected = isSelected
    StyleCard(card, isSelected, false)

    card:SetScript("OnClick", function() if onClick then onClick(card) end end)
    card:SetScript("OnEnter", function(self)
        if not self._selected then StyleCard(self, false, true) end
    end)
    card:SetScript("OnLeave", function(self)
        if not self._selected then StyleCard(self, false, false) end
    end)
    Style("card", card)
    return card
end

local function MarkCardSelected(card, cards)
    for _, c in pairs(cards) do
        c._selected = false
        StyleCard(c, false, false)
    end
    card._selected = true
    StyleCard(card, true, false)
end

-- Paint a miniature of the actual meter window onto a card.
--
-- The previous version read `skin.bars.barColor`, but the skin tables define
-- `skin.bar` (singular) and have no `barColor` at all — so every lookup missed
-- and all 31 cards drew the same hardcoded red/blue/blue on a slightly
-- different background. They were near indistinguishable, which defeated the
-- point of a preview.
--
-- What actually varies between skins is the bar TEXTURE, the empty-bar
-- backdrop, the border and the title bar. Those are what this draws. Bar fills
-- stay class-coloured because that is what the real meter shows.
local PREVIEW_CLASS_COLORS = {
    { 0.77, 0.12, 0.23 },  -- Death Knight red
    { 0.00, 0.44, 0.87 },  -- Shaman blue
    { 0.20, 0.58, 0.50 },  -- Monk green
}

local function PaintSkinPreview(card, skin, cardW)
    local win   = skin and skin.window or nil
    local title = skin and skin.titleBar or nil
    local bar   = skin and skin.bar or nil

    local function col(c, dr, dg, db, da)
        if not c then return dr, dg, db, da or 1 end
        return c.r or dr, c.g or dg, c.b or db, c.a or da or 1
    end

    local PAD, TOP = 4, 4
    local w = cardW - PAD * 2
    local body = card:CreateTexture(nil, "ARTWORK")
    body:SetSize(w, 34)
    body:SetPoint("TOP", 0, -TOP)
    body:SetColorTexture(col(win and win.backgroundColor, 0.05, 0.05, 0.06, 1))

    -- Window border — several skins are defined mainly by their frame colour.
    local br, bg2, bb, ba = col(win and win.borderColor, 0.18, 0.20, 0.25, 1)
    for _, p in ipairs({ { "TOPLEFT", "TOPRIGHT", 0, 0, w, 1 },
                         { "BOTTOMLEFT", "BOTTOMRIGHT", 0, 0, w, 1 } }) do
        local edge = card:CreateTexture(nil, "OVERLAY", nil, 3)
        edge:SetSize(p[5], p[6])
        edge:SetPoint(p[1], body, p[1], 0, 0)
        edge:SetColorTexture(br, bg2, bb, ba)
    end

    -- Title bar with its accent line.
    local tb = card:CreateTexture(nil, "ARTWORK", nil, 1)
    tb:SetSize(w, 7)
    tb:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
    tb:SetColorTexture(col(title and title.backgroundColor, 0.09, 0.09, 0.13, 1))

    local ar, ag, ab, aa = col(title and title.accentColor, 0.30, 0.55, 0.90, 1)
    if aa > 0.05 then
        local strip = card:CreateTexture(nil, "OVERLAY", nil, 2)
        strip:SetSize(w, math.max(1, math.min(3, (title and title.accentHeight) or 2)))
        strip:SetPoint("TOPLEFT", tb, "BOTTOMLEFT", 0, 0)
        strip:SetColorTexture(ar, ag, ab, aa)
    end

    -- Bars: the skin's own statusbar texture over the skin's own empty-bar
    -- backdrop. This is the part that actually distinguishes the skins.
    local texture
    if bar and bar.texture and LSM then
        local ok, fetched = pcall(LSM.Fetch, LSM, "statusbar", bar.texture)
        if ok then texture = fetched end
    end
    texture = texture or (bar and bar.fallbackTexture) or "Interface\\Buttons\\WHITE8X8"

    local BAR_H, GAP = 7, 2
    local widths = { 0.95, 0.70, 0.46 }
    for i = 1, 3 do
        local top = -(9 + (i - 1) * (BAR_H + GAP))

        local track = card:CreateTexture(nil, "ARTWORK", nil, 2)
        track:SetSize(w - 6, BAR_H)
        track:SetPoint("TOPLEFT", body, "TOPLEFT", 3, top)
        track:SetColorTexture(col(bar and bar.backgroundColor, 0.10, 0.10, 0.13, 0.55))

        local fill = card:CreateTexture(nil, "OVERLAY", nil, 1)
        fill:SetSize((w - 6) * widths[i], BAR_H)
        fill:SetPoint("TOPLEFT", track, "TOPLEFT", 0, 0)
        fill:SetTexture(texture)
        local c = PREVIEW_CLASS_COLORS[i]
        fill:SetVertexColor(c[1], c[2], c[3], 1)
    end
end

-- Re-resolve FONT against the current addon locale. Called once at panel
-- create time and again whenever the language switches, so subsequent
-- tab builds use a font that can render the chosen locale's glyphs.
local function ResolveFONT()
    if EDM.GetLocaleFont then
        local picked = EDM.GetLocaleFont()
        if type(picked) == "string" and picked ~= "" then
            FONT = picked
        end
    end
end
ResolveFONT()
ApplyTheme()
Config._ResolveFONT = ResolveFONT
local _rowIndex = 0

-- Track collapsible section states (persists while panel is open)
local _sectionStates = {}

-- Track open dropdown menus (only one should be open at a time)
local _activeDropdownMenu = nil
local function CloseActiveDropdown()
    if _activeDropdownMenu and _activeDropdownMenu:IsShown() then
        _activeDropdownMenu:Hide()
    end
    _activeDropdownMenu = nil
end

-- Live preview wrappers
local function LivePreview()
    if EDM.UI then EDM.UI:ApplySettings() end
end

local function LivePreviewFull()
    if EDM.UI then EDM.UI:ApplySettings() end
end

local function LiveRefresh()
    if EDM.UI then EDM.UI:Refresh() end
end

function Config:CreateQuickPanel()
    if self.quickPanel then return end

    local panel = CreateFrame("Frame", "EDMQuickSettings", UIParent, "BackdropTemplate")
    panel:SetSize(PANEL_WIDTH, PANEL_HEIGHT)
    panel:SetPoint("CENTER", 0, 30)
    panel:SetFrameStrata("DIALOG")
    panel:SetFrameLevel(100)
    panel:SetMovable(true)
    panel:EnableMouse(true)
    panel:SetClampedToScreen(true)
    panel:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    panel:SetBackdropColor(unpack(BG_DARK))
    panel:SetBackdropBorderColor(unpack(BORDER_MAIN))

    -- ── Title bar (clean iOS header) ──
    panel.titleBar = CreateFrame("Frame", nil, panel)
    panel.titleBar:SetHeight(52)
    panel.titleBar:SetPoint("TOPLEFT", 1, -1)
    panel.titleBar:SetPoint("TOPRIGHT", -1, -1)

    -- Light frosted fill
    panel.titleBar.bg = panel.titleBar:CreateTexture(nil, "BACKGROUND")
    panel.titleBar.bg:SetAllPoints()
    panel.titleBar.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    panel.titleBar.bg:SetVertexColor(unpack(TITLEBAR_BG))

    -- Bright top-edge highlight
    panel.titleBar.sheen = panel.titleBar:CreateTexture(nil, "BORDER")
    panel.titleBar.sheen:SetPoint("TOPLEFT", 0, 0)
    panel.titleBar.sheen:SetPoint("TOPRIGHT", 0, 0)
    panel.titleBar.sheen:SetHeight(1)
    panel.titleBar.sheen:SetTexture("Interface\\Buttons\\WHITE8X8")
    panel.titleBar.sheen:SetVertexColor(unpack(SHEEN_COLOR))

    -- Bottom separator
    panel.titleBar.sep = panel.titleBar:CreateTexture(nil, "ARTWORK")
    panel.titleBar.sep:SetHeight(1)
    panel.titleBar.sep:SetPoint("BOTTOMLEFT", 0, 0)
    panel.titleBar.sep:SetPoint("BOTTOMRIGHT", 0, 0)
    panel.titleBar.sep:SetTexture("Interface\\Buttons\\WHITE8X8")
    panel.titleBar.sep:SetVertexColor(unpack(DIVIDER_STRONG))

    -- Soft drop shadow below
    panel.titleBar.shadow = panel.titleBar:CreateTexture(nil, "OVERLAY", nil, 1)
    panel.titleBar.shadow:SetHeight(4)
    panel.titleBar.shadow:SetPoint("TOPLEFT", panel.titleBar, "BOTTOMLEFT", 0, 0)
    panel.titleBar.shadow:SetPoint("TOPRIGHT", panel.titleBar, "BOTTOMRIGHT", 0, 0)
    panel.titleBar.shadow:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(panel.titleBar.shadow, "VERTICAL", SHADOW_GRADIENT[1], SHADOW_GRADIENT[2], SHADOW_GRADIENT[3], SHADOW_GRADIENT[4], 0, 0, 0, 0)

    panel.titleBar:EnableMouse(true)
    panel.titleBar:RegisterForDrag("LeftButton")
    panel.titleBar:SetScript("OnDragStart", function() panel:StartMoving() end)
    panel.titleBar:SetScript("OnDragStop", function() panel:StopMovingOrSizing() end)

    -- ════════════════════════════════════════════════════════════════════
    -- HERO LOGO -- the addon's app icon (Textures/logo_128), next to the
    -- stacked "EPIC" / "DAMAGE METER" wordmark. Same artwork as the meter's
    -- title bar, the setup wizard and the minimap button.
    -- ════════════════════════════════════════════════════════════════════
    panel.titleBar.logo = CreateFrame("Frame", nil, panel.titleBar)
    panel.titleBar.logo:SetSize(44, 44)
    panel.titleBar.logo:SetPoint("LEFT", 14, 0)
    panel.titleBar.logo.art = panel.titleBar.logo:CreateTexture(nil, "ARTWORK")
    panel.titleBar.logo.art:SetAllPoints()
    panel.titleBar.logo.art:SetTexture("Interface\\AddOns\\EpicDamageMeter\\Textures\\logo_128")

    -- ── Stacked brand wordmark ──
    -- Small uppercase "EPIC" on top, big "DAMAGE METER" below, both
    -- next to the emblem. Reads as a hero brand block.
    panel.titleBar.brandTop = panel.titleBar:CreateFontString(nil, "OVERLAY")
    SF(panel.titleBar.brandTop, FONT, 9, "OUTLINE")
    panel.titleBar.brandTop:SetPoint("BOTTOMLEFT", panel.titleBar.logo, "RIGHT", 12, 4)
    panel.titleBar.brandTop:SetTextColor(1.00, 0.65, 0.20, 1)  -- ember orange
    panel.titleBar.brandTop:SetShadowOffset(1, -1)
    panel.titleBar.brandTop:SetShadowColor(0, 0, 0, 0.7)
    panel.titleBar.brandTop:SetText("EPIC")

    panel.titleBar.title = panel.titleBar:CreateFontString(nil, "OVERLAY")
    SF(panel.titleBar.title, FONT, 17, "OUTLINE")
    panel.titleBar.title:SetPoint("TOPLEFT", panel.titleBar.brandTop, "BOTTOMLEFT", 0, -1)
    panel.titleBar.title:SetShadowOffset(1, -1)
    panel.titleBar.title:SetShadowColor(0, 0, 0, 0.85)
    panel.titleBar.title:SetText("|cffffe6c0DAMAGE|r |cffffaa55METER|r")

    -- Breadcrumb separator + subtitle
    panel.titleBar.crumb = panel.titleBar:CreateFontString(nil, "OVERLAY")
    SF(panel.titleBar.crumb, FONT, 16, "")
    panel.titleBar.crumb:SetPoint("LEFT", panel.titleBar.title, "RIGHT", 12, 0)
    panel.titleBar.crumb:SetText("|")
    panel.titleBar.crumb:SetTextColor(unpack(CRUMB_COLOR))

    panel.titleBar.subtitle = panel.titleBar:CreateFontString(nil, "OVERLAY")
    SF(panel.titleBar.subtitle, FONT, 12, "")
    panel.titleBar.subtitle:SetPoint("LEFT", panel.titleBar.crumb, "RIGHT", 10, 0)
    panel.titleBar.subtitle:SetTextColor(unpack(TEXT_SECONDARY))
    panel.titleBar.subtitle:SetText("Settings")

    -- ── Wizard button: clean iOS pill ──
    panel.wizardBtn = CreateFrame("Button", nil, panel.titleBar, "BackdropTemplate")
    panel.wizardBtn:SetSize(160, 32)
    panel.wizardBtn:SetPoint("RIGHT", panel.titleBar, "RIGHT", -88, 0)
    panel.wizardBtn:SetBackdrop({edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
    panel.wizardBtn:SetBackdropBorderColor(ACCENT.r * 0.8, ACCENT.g * 0.8, ACCENT.b * 0.9, 0.50)

    -- Accent fill
    panel.wizardBtn.fill = panel.wizardBtn:CreateTexture(nil, "BACKGROUND")
    panel.wizardBtn.fill:SetPoint("TOPLEFT", 1, -1)
    panel.wizardBtn.fill:SetPoint("BOTTOMRIGHT", -1, 1)
    panel.wizardBtn.fill:SetTexture("Interface\\Buttons\\WHITE8X8")
    panel.wizardBtn.fill:SetVertexColor(ACCENT.r, ACCENT.g, ACCENT.b, 0.65)

    -- Icon
    panel.wizardBtn.icon = panel.wizardBtn:CreateTexture(nil, "OVERLAY")
    panel.wizardBtn.icon:SetSize(16, 16)
    panel.wizardBtn.icon:SetPoint("LEFT", 14, 0)
    panel.wizardBtn.icon:SetTexture("Interface\\GossipFrame\\HealerGossipIcon")
    panel.wizardBtn.icon:SetVertexColor(1, 1, 1, 1)

    -- Label
    panel.wizardBtn.label = panel.wizardBtn:CreateFontString(nil, "OVERLAY")
    SF(panel.wizardBtn.label, FONT, 11, "")
    panel.wizardBtn.label:SetPoint("LEFT", panel.wizardBtn.icon, "RIGHT", 8, 0)
    panel.wizardBtn.label:SetTextColor(1, 1, 1, 1)
    panel.wizardBtn.label:SetShadowOffset(0, 0)
    panel.wizardBtn.label:SetShadowColor(0, 0, 0, 0)
    panel.wizardBtn.label:SetText(L("Setup Wizard"))

    panel.wizardBtn:SetScript("OnEnter", function(btn)
        btn:SetBackdropBorderColor(ACCENT_HOT.r, ACCENT_HOT.g, ACCENT_HOT.b, 0.65)
        btn.fill:SetVertexColor(ACCENT_HOT.r, ACCENT_HOT.g, ACCENT_HOT.b, 0.80)
    end)
    panel.wizardBtn:SetScript("OnLeave", function(btn)
        btn:SetBackdropBorderColor(ACCENT.r, ACCENT.g, ACCENT.b, 0.40)
        btn.fill:SetVertexColor(ACCENT.r, ACCENT.g, ACCENT.b, 0.65)
    end)
    panel.wizardBtn:SetScript("OnClick", function()
        panel:Hide()
        C_Timer.After(0.1, function()
            if Config.wizardFrame then Config.wizardFrame:Hide(); Config.wizardFrame = nil end
            if Config.wizardOverlay then Config.wizardOverlay:Hide(); Config.wizardOverlay = nil end
            Config:ShowSetupWizard()
        end)
    end)

    -- ── Theme toggle button (sun/moon) ──
    -- Texture-based icons — Unicode ☀/☽ don't render in WoW game fonts.
    panel.themeBtn = CreateFrame("Button", nil, panel.titleBar)
    panel.themeBtn:SetSize(36, 52)
    panel.themeBtn:SetPoint("RIGHT", panel.titleBar, "RIGHT", -44, 0)
    panel.themeBtn.bg = panel.themeBtn:CreateTexture(nil, "BACKGROUND")
    panel.themeBtn.bg:SetAllPoints()
    panel.themeBtn.bg:SetColorTexture(1, 1, 1, 0)

    local CIRC = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
    local SUN_RGB  = {1.00, 0.82, 0.30}
    local MOON_RGB = {0.70, 0.76, 0.92}

    -- Sun icon group (gold circle + 8 rays) — shown in dark mode
    do
        local f = CreateFrame("Frame", nil, panel.themeBtn)
        f:SetSize(20, 20); f:SetPoint("CENTER")
        f.body = f:CreateTexture(nil, "ARTWORK", nil, 1)
        f.body:SetTexture(CIRC)
        f.body:SetSize(9, 9); f.body:SetPoint("CENTER")
        f.body:SetVertexColor(SUN_RGB[1], SUN_RGB[2], SUN_RGB[3])
        f.rays = {}
        for _, d in ipairs({
            {0, 7}, {0,-7}, {-7, 0}, {7, 0},
            {5, 5}, {-5, 5}, {5,-5}, {-5,-5},
        }) do
            local r = f:CreateTexture(nil, "ARTWORK")
            r:SetTexture(CIRC); r:SetSize(2.5, 2.5)
            r:SetPoint("CENTER", d[1], d[2])
            r:SetVertexColor(SUN_RGB[1], SUN_RGB[2], SUN_RGB[3])
            f.rays[#f.rays + 1] = r
        end
        panel.themeBtn.sunIcon = f
    end

    -- Moon crescent (silver circle + BG-colored cutout) — shown in light mode
    do
        local f = CreateFrame("Frame", nil, panel.themeBtn)
        f:SetSize(20, 20); f:SetPoint("CENTER")
        f.body = f:CreateTexture(nil, "ARTWORK", nil, 1)
        f.body:SetTexture(CIRC)
        f.body:SetSize(14, 14); f.body:SetPoint("CENTER", -1, 0)
        f.body:SetVertexColor(MOON_RGB[1], MOON_RGB[2], MOON_RGB[3])
        f.cutout = f:CreateTexture(nil, "ARTWORK", nil, 2)
        f.cutout:SetTexture(CIRC)
        f.cutout:SetSize(11, 11)
        f.cutout:SetPoint("CENTER", f.body, "CENTER", 4, 3)
        f.cutout:SetVertexColor(unpack(TITLEBAR_BG))
        panel.themeBtn.moonIcon = f
    end

    local function UpdateThemeIcon()
        local theme  = (EDM.db and EDM.db.profile and EDM.db.profile.settingsTheme) or "nova"
        local isLight = (theme == "light")
        local isArena = (theme == "arena")
        -- Both dark variants (dark, arena) show the sun icon so the button
        -- meaningfully toggles "lighter / darker"; in arena mode we tint
        -- the sun purple to hint the third state exists.
        panel.themeBtn.sunIcon:SetShown(not isLight)
        panel.themeBtn.moonIcon:SetShown(isLight)
        if isLight then
            panel.themeBtn.moonIcon.cutout:SetVertexColor(unpack(TITLEBAR_BG))
        elseif isArena then
            -- Tint the sun purple to signal we're in the arena theme.
            panel.themeBtn.sunIcon.body:SetVertexColor(0.85, 0.45, 1.00)
            for _, r in ipairs(panel.themeBtn.sunIcon.rays) do
                r:SetVertexColor(0.85, 0.45, 1.00)
            end
        else
            panel.themeBtn.sunIcon.body:SetVertexColor(SUN_RGB[1], SUN_RGB[2], SUN_RGB[3])
            for _, r in ipairs(panel.themeBtn.sunIcon.rays) do
                r:SetVertexColor(SUN_RGB[1], SUN_RGB[2], SUN_RGB[3])
            end
        end
    end
    panel.themeBtn.UpdateIcon = UpdateThemeIcon
    UpdateThemeIcon()

    panel.themeBtn:SetScript("OnClick", function()
        if EDM.db and EDM.db.profile then
            -- v2.4.15: cycle through 3 themes — dark → light → arena → dark.
            -- Arena is an ArenaCore-inspired purple variant.
            local cur  = EDM.db.profile.settingsTheme or "nova"
            local next = ({ nova = "light", light = "arena", arena = "dark", dark = "nova" })[cur] or "nova"
            EDM.db.profile.settingsTheme = next
            ApplyTheme()
            Config:RecolorPanel()
        end
    end)
    panel.themeBtn:SetScript("OnEnter", function(btn)
        local ar, ag, ab = ACCENT.r, ACCENT.g, ACCENT.b
        btn.sunIcon.body:SetVertexColor(ar, ag, ab)
        for _, r in ipairs(btn.sunIcon.rays) do r:SetVertexColor(ar, ag, ab) end
        btn.moonIcon.body:SetVertexColor(ar, ag, ab)
        btn.bg:SetColorTexture(ar, ag, ab, 0.08)
    end)
    panel.themeBtn:SetScript("OnLeave", function(btn)
        -- Delegate to UpdateThemeIcon so the arena-purple tint is preserved
        -- when we're in arena mode (default reset would force SUN_RGB).
        if btn.UpdateIcon then btn.UpdateIcon() end
        btn.moonIcon.body:SetVertexColor(MOON_RGB[1], MOON_RGB[2], MOON_RGB[3])
        btn.bg:SetColorTexture(1, 1, 1, 0)
    end)

    panel.closeBtn = CreateFrame("Button", nil, panel.titleBar)
    panel.closeBtn:SetSize(44, 52)
    panel.closeBtn:SetPoint("RIGHT", 0, 0)
    panel.closeBtn.bg = panel.closeBtn:CreateTexture(nil, "BACKGROUND")
    panel.closeBtn.bg:SetAllPoints()
    panel.closeBtn.bg:SetColorTexture(1, 1, 1, 0)
    panel.closeBtn.icon = panel.closeBtn:CreateTexture(nil, "OVERLAY")
    panel.closeBtn.icon:SetSize(16, 16)
    panel.closeBtn.icon:SetPoint("CENTER", 0, 0)
    panel.closeBtn.icon:SetTexture(ICON_PATH .. "icon_close")
    panel.closeBtn.icon:SetVertexColor(unpack(ICON_DIM))
    panel.closeBtn:SetScript("OnClick", function() panel:Hide() end)
    panel.closeBtn:SetScript("OnEnter", function(btn)
        btn.icon:SetVertexColor(0.90, 0.30, 0.30, 1)
        btn.bg:SetColorTexture(0.90, 0.25, 0.25, 0.12)
    end)
    panel.closeBtn:SetScript("OnLeave", function(btn)
        btn.icon:SetVertexColor(unpack(ICON_DIM))
        btn.bg:SetColorTexture(1, 1, 1, 0)
    end)

    -- ── Tagline banner (ArenaCore-inspired) ──
    -- Narrow strip below the title with a rotating EDM-themed tagline.
    -- Most visible in the Arena theme where the gradient matches the
    -- purple aesthetic; the other themes get a subtler version.
    panel.taglineBar = CreateFrame("Frame", nil, panel)
    panel.taglineBar:SetHeight(22)
    panel.taglineBar:SetPoint("TOPLEFT", panel.titleBar, "BOTTOMLEFT", 1, -1)
    panel.taglineBar:SetPoint("TOPRIGHT", panel.titleBar, "BOTTOMRIGHT", -1, -1)

    panel.taglineBar.bg = panel.taglineBar:CreateTexture(nil, "BACKGROUND")
    panel.taglineBar.bg:SetAllPoints()
    panel.taglineBar.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    -- Gradient set in RecolorPanel so it follows the theme.

    panel.taglineBar.text = panel.taglineBar:CreateFontString(nil, "OVERLAY")
    -- No outline: at 11px it turned a one-line subtitle into a banner
    -- with a black halo. A soft shadow carries it on every theme.
    SF(panel.taglineBar.text, FONT, 11, "")
    panel.taglineBar.text:SetPoint("CENTER", 0, 0)
    panel.taglineBar.text:SetShadowOffset(1, -1)
    panel.taglineBar.text:SetShadowColor(0, 0, 0, 0.45)

    -- Rotate taglines across openings so the panel feels alive.
    local taglines = {
        "Track every hit. Own every fight.",
        "Numbers don't lie — read the meter.",
        "From pull to parse, every cooldown counted.",
        "Know your damage. Earn the kill.",
        "Big numbers. Cleaner reads. Fewer surprises.",
    }
    panel.taglineBar._lines = taglines
    panel.taglineBar.RotateTagline = function(self)
        local idx = math.random(1, #self._lines)
        self.text:SetText(self._lines[idx])
    end
    panel.taglineBar:RotateTagline()
    panel:HookScript("OnShow", function() panel.taglineBar:RotateTagline() end)

    -- ── Left sidebar ──
    -- Anchored below titlebar (52px) + taglineBar (22px) + 1px gap = -75.
    panel.sidebar = CreateFrame("Frame", nil, panel, "BackdropTemplate")
    panel.sidebar:SetWidth(SIDEBAR_WIDTH)
    panel.sidebar:SetPoint("TOPLEFT", 1, -75)
    panel.sidebar:SetPoint("BOTTOMLEFT", 1, 1)
    panel.sidebar:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8"})
    panel.sidebar:SetBackdropColor(unpack(BG_SIDEBAR))

    -- Clean right divider
    panel.sidebar.divider = panel.sidebar:CreateTexture(nil, "OVERLAY")
    panel.sidebar.divider:SetWidth(1)
    panel.sidebar.divider:SetPoint("TOPRIGHT", 0, 0)
    panel.sidebar.divider:SetPoint("BOTTOMRIGHT", 0, 0)
    panel.sidebar.divider:SetTexture("Interface\\Buttons\\WHITE8X8")
    panel.sidebar.divider:SetVertexColor(unpack(SIDEBAR_DIVIDER))

    local ICON_PATH = "Interface\\AddOns\\EpicDamageMeter\\Textures\\"
    local categories = {
        {name = "Appearance", icon = ICON_PATH .. "nav_appearance", custom = true, builder = "BuildAppearanceTab"},
        {name = "Window",     icon = ICON_PATH .. "nav_window", custom = true, builder = "BuildWindowTab"},
        {name = "Settings",   icon = ICON_PATH .. "nav_settings", custom = true, builder = "BuildSettingsTab"},
        -- Hidden: none of its five settings is read by anything (no Mythic+ end
    -- panel, boss-pull segments, trash merging or DPS mode exists), so the
    -- tab was a set of switches wired to nothing. `dead = true` keeps the
    -- builder in place for the day those features exist.
        {name = "Mythic Dungeon",   icon = ICON_PATH .. "nav_mythic", custom = true, retailOnly = true, dead = true, builder = "BuildMythicDungeonTab"},
        {name = "Broadcaster Tools", icon = ICON_PATH .. "nav_broadcast", custom = true, retailOnly = true, builder = "BuildBroadcasterToolsTab"},
        {name = "Tools",      icon = ICON_PATH .. "nav_tools", custom = true, builder = "BuildToolsTab"},
        {name = "Debug",      icon = ICON_PATH .. "nav_debug", custom = true, builder = "BuildDebugTab"},
        {name = "Snake",      icon = ICON_PATH .. "nav_snake", custom = true, builder = "BuildSnakeTab"},
        {name = "Profiles",   icon = ICON_PATH .. "nav_profiles", custom = true, builder = "BuildProfilesTab"},
        {name = "Language",   icon = ICON_PATH .. "nav_language", custom = true, builder = "BuildLanguageTab"},
        {name = "Credits",    icon = ICON_PATH .. "nav_credits", custom = true, builder = "BuildCreditsTab"},
    }
    panel.navBtns = {}
    panel.selectedTab = 1

    -- Filter out categories not available on this client
    local filteredCategories = {}
    for _, cat in ipairs(categories) do
        if (not cat.retailOnly or EDM.hasMythicPlus) and not cat.dead then
            filteredCategories[#filteredCategories + 1] = cat
        end
    end
    categories = filteredCategories
    panel.categories = categories  -- store for SelectTab lookup

    for i, cat in ipairs(categories) do
        local btn = CreateFrame("Button", nil, panel.sidebar)
        btn:SetHeight(40)
        btn:SetPoint("TOPLEFT", 8, -((i - 1) * 44) - 14)
        btn:SetPoint("RIGHT", panel.sidebar, "RIGHT", -8, 0)

        -- Background fill (visible when selected or hovered)
        btn.bg = btn:CreateTexture(nil, "BACKGROUND")
        btn.bg:SetAllPoints()
        btn.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
        btn.bg:SetVertexColor(0, 0, 0, 0)

        -- Left accent bar (visible when selected)
        btn.accent = btn:CreateTexture(nil, "OVERLAY")
        btn.accent:SetWidth(3)
        btn.accent:SetPoint("TOPLEFT", 0, -4)
        btn.accent:SetPoint("BOTTOMLEFT", 0, 4)
        btn.accent:SetTexture("Interface\\Buttons\\WHITE8X8")
        btn.accent:SetVertexColor(ACCENT.r, ACCENT.g, ACCENT.b, 1)
        btn.accent:Hide()

        btn.icon = btn:CreateTexture(nil, "ARTWORK")
        btn.icon:SetSize(22, 22)
        btn.icon:SetPoint("LEFT", 14, 0)
        btn.icon:SetTexture(cat.icon)
        if not cat.custom then
            btn.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            btn.icon:SetDesaturated(true)
        end
        btn.icon:SetVertexColor(unpack(TEXT_SECONDARY))

        btn.label = btn:CreateFontString(nil, "OVERLAY")
        SF(btn.label, FONT, 12, "")
        btn.label:SetPoint("LEFT", btn.icon, "RIGHT", 12, 0)
        btn.label:SetText(L(cat.name))
        btn.label:SetTextColor(unpack(TEXT_SECONDARY))

        btn:SetScript("OnClick", function() Config:SelectTab(i) end)
        btn:SetScript("OnEnter", function(b)
            if panel.selectedTab ~= i then
                b.bg:SetVertexColor(unpack(NAV_HOVER_BG))
                b.icon:SetVertexColor(unpack(NAV_HOVER_ICON))
                b.label:SetTextColor(unpack(NAV_HOVER_TEXT))
            end
        end)
        btn:SetScript("OnLeave", function(b)
            if panel.selectedTab ~= i then
                b.bg:SetVertexColor(0, 0, 0, 0)
                b.icon:SetVertexColor(unpack(TEXT_SECONDARY))
                b.label:SetTextColor(unpack(TEXT_SECONDARY))
            end
        end)

        panel.navBtns[i] = btn
    end

    -- ── Sidebar bottom buttons ──
    local sideBottom = CreateFrame("Frame", nil, panel.sidebar)
    sideBottom:SetHeight(92)
    sideBottom:SetPoint("BOTTOMLEFT", 8, 12)
    sideBottom:SetPoint("BOTTOMRIGHT", -8, 12)

    sideBottom.sep = sideBottom:CreateTexture(nil, "OVERLAY")
    sideBottom.sep:SetHeight(1)
    sideBottom.sep:SetPoint("TOPLEFT", 4, 0)
    sideBottom.sep:SetPoint("TOPRIGHT", -4, 0)
    sideBottom.sep:SetTexture("Interface\\Buttons\\WHITE8X8")
    sideBottom.sep:SetVertexColor(unpack(SIDEBAR_SEP))

    -- Clean iOS-style action button
    local function MakeActionButton(parent, color, hoverColor, label, iconFile)
        local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
        b:SetHeight(32)
        b:SetBackdrop({edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
        b:SetBackdropBorderColor(color[1], color[2], color[3], 0.35)

        -- Translucent fill
        b.fill = b:CreateTexture(nil, "BACKGROUND")
        b.fill:SetPoint("TOPLEFT", 1, -1)
        b.fill:SetPoint("BOTTOMRIGHT", -1, 1)
        b.fill:SetTexture("Interface\\Buttons\\WHITE8X8")
        b.fill:SetVertexColor(color[1] * 0.55, color[2] * 0.55, color[3] * 0.55, 0.70)

        b.text = b:CreateFontString(nil, "OVERLAY")
        SF(b.text, FONT, 11, "")
        b.text:SetPoint("CENTER")
        b.text:SetText(label)
        b.text:SetTextColor(0.98, 0.98, 0.98, 1)
        b.text:SetShadowOffset(0, 0)
        b.text:SetShadowColor(0, 0, 0, 0)

        -- Optional line icon ahead of the label; the label shifts right by
        -- half its width so the pair stays centred.
        if iconFile then
            b.icon = b:CreateTexture(nil, "OVERLAY")
            b.icon:SetSize(14, 14)
            b.icon:SetTexture(ICON_PATH .. iconFile)
            b.icon:SetVertexColor(0.98, 0.98, 0.98, 0.95)
            b.text:ClearAllPoints()
            b.text:SetPoint("CENTER", 10, 0)
            b.icon:SetPoint("RIGHT", b.text, "LEFT", -6, 0)
        end

        b._color = color
        b._hoverColor = hoverColor
        b:SetScript("OnEnter", function(s)
            s:SetBackdropBorderColor(hoverColor[1], hoverColor[2], hoverColor[3], 0.55)
            s.fill:SetVertexColor(hoverColor[1] * 0.65, hoverColor[2] * 0.65, hoverColor[3] * 0.65, 0.85)
        end)
        b:SetScript("OnLeave", function(s)
            s:SetBackdropBorderColor(color[1], color[2], color[3], 0.35)
            s.fill:SetVertexColor(color[1] * 0.55, color[2] * 0.55, color[3] * 0.55, 0.70)
        end)
        return b
    end

    -- Red "danger" button
    local resetBtn = MakeActionButton(sideBottom,
        {0.85, 0.28, 0.30},
        {1.0, 0.36, 0.38}, "Reset Data", "nav_trash")
    resetBtn:SetPoint("TOPLEFT", 0, -14)
    resetBtn:SetPoint("TOPRIGHT", 0, -14)
    resetBtn:SetScript("OnClick", function() StaticPopup_Show("EDM_CONFIRM_RESET") end)

    -- Blue "confirm" button
    local reloadBtn = MakeActionButton(sideBottom,
        {ACCENT.r, ACCENT.g, ACCENT.b},
        {ACCENT_HOT.r, ACCENT_HOT.g, ACCENT_HOT.b}, "Reload UI", "nav_reload")
    reloadBtn:SetPoint("TOPLEFT", resetBtn, "BOTTOMLEFT", 0, -8)
    reloadBtn:SetPoint("TOPRIGHT", resetBtn, "BOTTOMRIGHT", 0, -8)
    reloadBtn:SetScript("OnClick", function() panel:Hide(); ReloadUI() end)

    -- ── Version + branding footer ──
    -- Anchor to the BOTTOM of the sidebar (not below Reload UI) so it
    -- sits at the bottom edge of the panel instead of floating in mid-
    -- air below the buttons. Thin separator line above keeps it grouped
    -- with the action buttons visually.
    panel.versionFooter = CreateFrame("Frame", nil, sideBottom)
    panel.versionFooter:SetHeight(20)
    panel.versionFooter:SetPoint("BOTTOMLEFT", sideBottom, "BOTTOMLEFT", 0, 6)
    panel.versionFooter:SetPoint("BOTTOMRIGHT", sideBottom, "BOTTOMRIGHT", 0, 6)

    -- Thin separator line above the version label
    panel.versionFooter.sep = panel.versionFooter:CreateTexture(nil, "ARTWORK")
    panel.versionFooter.sep:SetHeight(1)
    panel.versionFooter.sep:SetPoint("TOPLEFT", 6, 0)
    panel.versionFooter.sep:SetPoint("TOPRIGHT", -6, 0)
    panel.versionFooter.sep:SetColorTexture(DIVIDER[1], DIVIDER[2], DIVIDER[3], DIVIDER[4] or 0.25)

    panel.versionFooter.text = panel.versionFooter:CreateFontString(nil, "OVERLAY")
    SF(panel.versionFooter.text, FONT, 9, "")
    panel.versionFooter.text:SetPoint("CENTER", 0, -2)
    panel.versionFooter.text:SetTextColor(unpack(TEXT_DIM))
    local ver = "?"
    if _G.C_AddOns and _G.C_AddOns.GetAddOnMetadata then
        ver = _G.C_AddOns.GetAddOnMetadata("EpicDamageMeter", "Version") or ver
    elseif _G.GetAddOnMetadata then
        ver = _G.GetAddOnMetadata("EpicDamageMeter", "Version") or ver
    end
    panel.versionFooter.text:SetText(EDM.Constants.Wordmark(true) .. "  v" .. ver)

    -- ── Content area ──
    panel.contentFrame = CreateFrame("Frame", nil, panel, "BackdropTemplate")
    panel.contentFrame:SetPoint("TOPLEFT", panel.sidebar, "TOPRIGHT", 0, 0)
    panel.contentFrame:SetPoint("BOTTOMRIGHT", -1, 1)
    panel.contentFrame:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8"})
    panel.contentFrame:SetBackdropColor(unpack(BG_CONTENT))

    panel.scrollFrame = CreateFrame("ScrollFrame", nil, panel.contentFrame, "UIPanelScrollFrameTemplate")
    panel.scrollFrame:SetPoint("TOPLEFT", 0, 0)
    panel.scrollFrame:SetPoint("BOTTOMRIGHT", -22, 0)

    panel.scrollChild = CreateFrame("Frame", nil, panel.scrollFrame)
    panel.scrollChild:SetWidth(PANEL_WIDTH - SIDEBAR_WIDTH - 30)
    panel.scrollChild:SetHeight(800)
    panel.scrollFrame:SetScrollChild(panel.scrollChild)

    local scrollBar = panel.scrollFrame.ScrollBar
    if scrollBar then
        scrollBar:ClearAllPoints()
        scrollBar:SetPoint("TOPRIGHT", panel.contentFrame, "TOPRIGHT", -4, -18)
        scrollBar:SetPoint("BOTTOMRIGHT", panel.contentFrame, "BOTTOMRIGHT", -4, 18)
    end

    panel.scrollFrame:HookScript("OnMouseWheel", function() CloseActiveDropdown() end)

    StaticPopupDialogs["EDM_CONFIRM_RESET"] = {
        text = L("Are you sure you want to reset all EpicDamageMeter data?"),
        button1 = L("Yes"), button2 = L("No"),
        OnAccept = function() if EDM.Core then EDM.Core:Reset() end end,
        timeout = 0, whileDead = true, hideOnEscape = true,
    }

    panel.resetBtn, panel.reloadBtn = resetBtn, reloadBtn
    Style("panel", panel)

    panel:Hide()
    self.quickPanel = panel
    self:SelectTab(1)
end

-- Find tab index by builder/name (avoids hardcoded indices that break when tabs are added)
function Config:FindTabIndex(builderOrName)
    local panel = self.quickPanel
    if not panel or not panel.categories then return nil end
    for i, cat in ipairs(panel.categories) do
        if cat.builder == builderOrName or cat.name == builderOrName then return i end
    end
    return nil
end

function Config:SelectTab(index)
    local panel = self.quickPanel
    if not panel then return end
    CloseActiveDropdown()
    panel.selectedTab = index

    ResolveFONT()
    ApplyTheme()

    for i, btn in ipairs(panel.navBtns) do
        if i == index then
            btn.bg:SetVertexColor(unpack(NAV_HOVER_BG))
            btn.accent:Show()
            btn.accent:SetVertexColor(ACCENT.r, ACCENT.g, ACCENT.b, 1)
            btn.label:SetTextColor(unpack(TEXT_PRIMARY))
            SF(btn.label, FONT, 12, "")
            btn.icon:SetVertexColor(ACCENT.r, ACCENT.g, ACCENT.b, 1)
        else
            btn.bg:SetVertexColor(0, 0, 0, 0)
            btn.accent:Hide()
            btn.label:SetTextColor(unpack(TEXT_SECONDARY))
            SF(btn.label, FONT, 12, "")
            btn.icon:SetVertexColor(unpack(TEXT_SECONDARY))
        end
    end

    Style("nav", panel)

    for _, child in ipairs({panel.scrollChild:GetChildren()}) do child:Hide(); child:SetParent(nil) end
    for _, region in ipairs({panel.scrollChild:GetRegions()}) do region:Hide(); region:SetParent(nil) end

    -- Clear embedded console refs + live-refresh callback when leaving Debug tab
    panel._dbgOutput  = nil
    panel._dbgScrollF = nil
    if EDM.DebugConsole then EDM.DebugConsole._onLineAdded = nil end

    -- Stop snake game loop when leaving Snake tab
    if panel._snakeGrid then
        panel._snakeGrid:SetScript("OnUpdate", nil)
        panel._snakeGrid = nil
    end
    if panel._snakeKeyBox then
        panel._snakeKeyBox:ClearFocus()
        panel._snakeKeyBox = nil
    end

    _rowIndex = 0

    local cat = panel.categories and panel.categories[index]
    if cat and cat.builder and self[cat.builder] then
        self[cat.builder](self)
    end

    panel.scrollFrame:SetVerticalScroll(0)
end

-- Recolor all persistent panel elements after theme change
function Config:RecolorPanel()
    local panel = self.quickPanel
    if not panel then return end

    panel:SetBackdropColor(unpack(BG_DARK))
    panel:SetBackdropBorderColor(unpack(BORDER_MAIN))

    -- Title bar
    panel.titleBar.bg:SetVertexColor(unpack(TITLEBAR_BG))
    panel.titleBar.sheen:SetVertexColor(unpack(SHEEN_COLOR))
    panel.titleBar.sep:SetVertexColor(unpack(DIVIDER_STRONG))
    EDM_SG(panel.titleBar.shadow, "VERTICAL", SHADOW_GRADIENT[1], SHADOW_GRADIENT[2], SHADOW_GRADIENT[3], SHADOW_GRADIENT[4], 0, 0, 0, 0)
    panel.titleBar.subtitle:SetTextColor(unpack(TEXT_SECONDARY))
    panel.titleBar.crumb:SetTextColor(unpack(CRUMB_COLOR))

    -- Wizard button
    panel.wizardBtn:SetBackdropBorderColor(ACCENT.r * 0.8, ACCENT.g * 0.8, ACCENT.b * 0.9, 0.50)
    panel.wizardBtn.fill:SetVertexColor(ACCENT.r, ACCENT.g, ACCENT.b, 0.65)

    -- Close button
    panel.closeBtn.icon:SetVertexColor(unpack(ICON_DIM))

    -- Theme toggle button
    if panel.themeBtn and panel.themeBtn.UpdateIcon then
        panel.themeBtn.UpdateIcon()
    end

    -- Tagline banner — accent gradient per theme.
    if panel.taglineBar and panel.taglineBar.bg then
        local theme = (EDM.db and EDM.db.profile and EDM.db.profile.settingsTheme) or "nova"
        if theme == "arena" then
            -- Bold orange-to-purple wash — the ArenaCore tagline look
            EDM_SG(panel.taglineBar.bg, "HORIZONTAL",
                0.95, 0.55, 0.20, 0.85,   -- orange left
                ACCENT.r, ACCENT.g, ACCENT.b, 0.85)  -- purple right
            panel.taglineBar.text:SetTextColor(1, 1, 1, 1)
        elseif theme == "light" then
            EDM_SG(panel.taglineBar.bg, "HORIZONTAL",
                ACCENT.r, ACCENT.g, ACCENT.b, 0.18,
                ACCENT.r, ACCENT.g, ACCENT.b, 0.08)
            panel.taglineBar.text:SetTextColor(0.15, 0.20, 0.30, 1)
        else  -- dark
            EDM_SG(panel.taglineBar.bg, "HORIZONTAL",
                ACCENT.r * 0.5, ACCENT.g * 0.5, ACCENT.b * 0.7, 0.34,
                ACCENT.r * 0.2, ACCENT.g * 0.2, ACCENT.b * 0.3, 0.16)
            panel.taglineBar.text:SetTextColor(0.80, 0.83, 0.90, 1)
        end
    end

    -- Sidebar
    panel.sidebar:SetBackdropColor(unpack(BG_SIDEBAR))
    panel.sidebar.divider:SetVertexColor(unpack(SIDEBAR_DIVIDER))

    -- Content
    panel.contentFrame:SetBackdropColor(unpack(BG_CONTENT))

    -- Invalidate wizard so it rebuilds with new palette on next open
    if self.wizardFrame then self.wizardFrame:Hide(); self.wizardFrame = nil end
    if self.wizardOverlay then self.wizardOverlay:Hide(); self.wizardOverlay = nil end

    Style("panel", panel)

    -- Rebuild current tab with new palette
    self:SelectTab(panel.selectedTab)
end

--- Row builders ---

function Config:CreateSection(yOffset, sectionId, text, defaultOpen)
    local panel = self.quickPanel
    if _sectionStates[sectionId] == nil then
        _sectionStates[sectionId] = defaultOpen ~= false
    end
    local isOpen = _sectionStates[sectionId]

    local topGap = (yOffset == 0) and 12 or 20

    local header = CreateFrame("Button", nil, panel.scrollChild)
    header:SetHeight(40)
    header:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 0, -yOffset - topGap)
    header:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", 0, -yOffset - topGap)

    -- Theme-aware section header styling. Three flavours:
    --   dark  → deep slate bg + subtle accent-tinted depth gradient
    --   light → light card bg + barely-there accent tint
    --   arena → near-black bg + thick saturated purple border + heavy gradient
    -- The "arena" variant is the ArenaCore-inspired look: section cards
    -- have a bold colored outline that visually frames each group.
    local themeName = (EDM.db and EDM.db.profile and EDM.db.profile.settingsTheme) or "nova"
    local isLight = (themeName == "light")
    local isArena = (themeName == "arena")
    local isDark  = not isLight  -- arena counts as dark for outline/shadow decisions

    -- Accent stripe alphas, resting and hovered. Zero means "not drawn":
    -- the textures still exist so the hover handlers below stay simple.
    local aTop,    aBot,    aLeft    = isArena and 0.55 or 0, isArena and 0.85 or 0, isArena and 0.75 or 0.60
    local aTopHot, aBotHot, aLeftHot = isArena and 0.85 or 0, isArena and 1.00 or 0, isArena and 1.00 or 0.95

    header.bg = header:CreateTexture(nil, "BACKGROUND")
    header.bg:SetPoint("TOPLEFT", 6, 0)
    header.bg:SetPoint("BOTTOMRIGHT", -6, 0)
    header.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    header.bg:SetVertexColor(BG_CARD[1], BG_CARD[2], BG_CARD[3], BG_CARD[4])

    -- Inner depth gradient — visible on dark/arena, near-invisible on light.
    header.bgGrad = header:CreateTexture(nil, "BACKGROUND", nil, 1)
    header.bgGrad:SetPoint("TOPLEFT", 6, 0)
    header.bgGrad:SetPoint("BOTTOMRIGHT", -6, 0)
    header.bgGrad:SetTexture("Interface\\Buttons\\WHITE8X8")
    if _G.EDM_SG then
        if isArena then
            -- Heavy purple wash horizontally, full alpha at left
            EDM_SG(header.bgGrad, "HORIZONTAL",
                ACCENT.r * 0.55, ACCENT.g * 0.30, ACCENT.b * 0.85, 0.65,
                ACCENT.r * 0.20, ACCENT.g * 0.10, ACCENT.b * 0.30, 0.20)
        elseif isLight then
            -- Light mode: barely-there accent tint at left, fades to 0
            EDM_SG(header.bgGrad, "HORIZONTAL",
                ACCENT.r, ACCENT.g, ACCENT.b, 0.10,
                ACCENT.r, ACCENT.g, ACCENT.b, 0)
        else
            -- Dark mode (default)
            EDM_SG(header.bgGrad, "HORIZONTAL",
                ACCENT.r * 0.20, ACCENT.g * 0.20, ACCENT.b * 0.20, 0.45,
                BG_CARD[1], BG_CARD[2], BG_CARD[3], 0)
        end
    end

    -- Border — arena theme gets a thick saturated purple outline like the
    -- ArenaCore section cards. Other themes use a 1px subtle border.
    header.border = CreateFrame("Frame", nil, header, "BackdropTemplate")
    header.border:SetPoint("TOPLEFT", 6, 0)
    header.border:SetPoint("BOTTOMRIGHT", -6, 0)
    header.border:SetBackdrop({
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = isArena and 2 or 1,
    })
    header.border:SetBackdropBorderColor(BG_CARD_BORDER[1], BG_CARD_BORDER[2], BG_CARD_BORDER[3], BG_CARD_BORDER[4])
    header.border:EnableMouse(false)

    -- Accent stripes: top (thin) + bottom (thicker) + left vertical (3px)
    header.accentTop = header:CreateTexture(nil, "ARTWORK", nil, 2)
    header.accentTop:SetHeight(1)
    header.accentTop:SetPoint("TOPLEFT", 7, -1)
    header.accentTop:SetPoint("TOPRIGHT", -7, -1)
    header.accentTop:SetColorTexture(ACCENT.r, ACCENT.g, ACCENT.b, aTop)

    header.accentBot = header:CreateTexture(nil, "ARTWORK", nil, 2)
    header.accentBot:SetHeight(2)
    header.accentBot:SetPoint("BOTTOMLEFT", 7, 1)
    header.accentBot:SetPoint("BOTTOMRIGHT", -7, 1)
    header.accentBot:SetColorTexture(ACCENT.r, ACCENT.g, ACCENT.b, aBot)

    header.accentLeft = header:CreateTexture(nil, "ARTWORK", nil, 2)
    header.accentLeft:SetWidth(3)
    header.accentLeft:SetPoint("TOPLEFT", 7, -1)
    header.accentLeft:SetPoint("BOTTOMLEFT", 7, 1)
    header.accentLeft:SetColorTexture(ACCENT.r, ACCENT.g, ACCENT.b, aLeft)

    -- Section title — outline + shadow are great on dark text-on-dark-bg
    -- (white-on-deep-slate) but they make dark-text-on-light-bg look like
    -- it has a black halo. Pick per-theme.
    --   light  → no outline, dark text
    --   dark   → white outlined text
    --   arena  → BOLD UPPERCASE in accent purple (matches ArenaCore vibe)
    header.text = header:CreateFontString(nil, "OVERLAY")
    -- Outline AND shadow at 12px gave the label a black halo. Only the
    -- arena theme, whose headers are meant to be loud, keeps the outline.
    SF(header.text, FONT, isArena and 13 or 12, isArena and "OUTLINE" or "")
    header.text:SetPoint("LEFT", 22, 0)
    if isArena then
        header.text:SetText((text or ""):upper())
        header.text:SetTextColor(ACCENT.r, ACCENT.g, ACCENT.b, 1)
    else
        header.text:SetText(text)
        header.text:SetTextColor(unpack(TEXT_PRIMARY))
    end
    if isDark then
        header.text:SetShadowOffset(1, -1)
        header.text:SetShadowColor(0, 0, 0, 0.75)
    else
        header.text:SetShadowOffset(0, 0)
        header.text:SetShadowColor(0, 0, 0, 0)
    end

    -- Right-side collapse chevron (+ / -) — tinted with accent on hover
    header.arrow = header:CreateFontString(nil, "OVERLAY")
    SF(header.arrow, FONT, 14, isArena and "OUTLINE" or "")
    header.arrow:SetPoint("RIGHT", -20, 0)
    header.arrow:SetText(isOpen and "-" or "+")
    header.arrow:SetTextColor(ACCENT.r * 0.85, ACCENT.g * 0.85, ACCENT.b * 0.85, 1)

    header:SetScript("OnClick", function()
        _sectionStates[sectionId] = not _sectionStates[sectionId]
        self:SelectTab(panel.selectedTab)
    end)
    header:SetScript("OnEnter", function()
        header.bg:SetVertexColor(BG_CARD[1] * 1.05, BG_CARD[2] * 1.05, BG_CARD[3] * 1.10, math.min(1, BG_CARD[4] + 0.10))
        header.border:SetBackdropBorderColor(ACCENT.r * 0.55, ACCENT.g * 0.55, ACCENT.b * 0.65, 0.85)
        header.arrow:SetTextColor(ACCENT.r, ACCENT.g, ACCENT.b, 1)
        header.accentTop:SetColorTexture(ACCENT.r, ACCENT.g, ACCENT.b, aTopHot)
        header.accentBot:SetColorTexture(ACCENT.r, ACCENT.g, ACCENT.b, aBotHot)
        header.accentLeft:SetColorTexture(ACCENT.r, ACCENT.g, ACCENT.b, aLeftHot)
    end)
    header:SetScript("OnLeave", function()
        header.bg:SetVertexColor(BG_CARD[1], BG_CARD[2], BG_CARD[3], BG_CARD[4])
        header.border:SetBackdropBorderColor(BG_CARD_BORDER[1], BG_CARD_BORDER[2], BG_CARD_BORDER[3], BG_CARD_BORDER[4])
        header.arrow:SetTextColor(ACCENT.r * 0.85, ACCENT.g * 0.85, ACCENT.b * 0.85, 1)
        header.accentTop:SetColorTexture(ACCENT.r, ACCENT.g, ACCENT.b, aTop)
        header.accentBot:SetColorTexture(ACCENT.r, ACCENT.g, ACCENT.b, aBot)
        header.accentLeft:SetColorTexture(ACCENT.r, ACCENT.g, ACCENT.b, aLeft)
    end)

    Style("section", header)
    _rowIndex = 0
    return 40 + topGap + 6, isOpen
end

function Config:CreateToggleRow(yOffset, label, tooltip, getValue, setValue)
    label = L(label)
    if tooltip then tooltip = L(tooltip) end
    local panel = self.quickPanel
    _rowIndex = _rowIndex + 1

    local row = CreateFrame("Frame", nil, panel.scrollChild)
    row:SetHeight(36)
    row:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -yOffset)
    row:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -14, -yOffset)

    -- Hover bg
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetPoint("TOPLEFT", 6, 0)
    row.bg:SetPoint("BOTTOMRIGHT", -6, 0)
    row.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    row.bg:SetVertexColor(0, 0, 0, 0)

    -- Subtle divider
    row.divider = row:CreateTexture(nil, "ARTWORK")
    row.divider:SetHeight(1)
    row.divider:SetPoint("BOTTOMLEFT", 18, 0)
    row.divider:SetPoint("BOTTOMRIGHT", -18, 0)
    row.divider:SetColorTexture(unpack(DIVIDER))

    -- iOS-style toggle: 46x24 pill with white knob
    local TOGGLE_W, TOGGLE_H = 46, 24
    row.toggle = CreateFrame("Button", nil, row, "BackdropTemplate")
    row.toggle:SetSize(TOGGLE_W, TOGGLE_H)
    row.toggle:SetPoint("RIGHT", -18, 0)
    row.toggle:SetBackdrop({edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})

    row.label = row:CreateFontString(nil, "OVERLAY")
    SF(row.label, FONT, 11, "")
    row.label:SetPoint("LEFT", 18, 0)
    row.label:SetPoint("RIGHT", row.toggle, "LEFT", -12, 0)
    row.label:SetJustifyH("LEFT")
    row.label:SetWordWrap(false)
    row.label:SetTextColor(unpack(TEXT_PRIMARY))
    row.label:SetText(label)

    -- Track fill
    row.toggle.fill = row.toggle:CreateTexture(nil, "BACKGROUND")
    row.toggle.fill:SetPoint("TOPLEFT", 1, -1)
    row.toggle.fill:SetPoint("BOTTOMRIGHT", -1, 1)
    row.toggle.fill:SetTexture("Interface\\Buttons\\WHITE8X8")

    -- White circular knob (larger, centered vertically)
    row.toggle.knob = row.toggle:CreateTexture(nil, "OVERLAY")
    row.toggle.knob:SetSize(18, 18)
    row.toggle.knob:SetTexture("Interface\\Buttons\\WHITE8X8")

    local function UpdateVisual()
        if getValue() then
            -- ON: green track, white knob on right
            row.toggle:SetBackdropBorderColor(TOGGLE_ON.r * 0.8, TOGGLE_ON.g * 0.8, TOGGLE_ON.b * 0.8, 0.65)
            row.toggle.fill:SetVertexColor(TOGGLE_ON.r, TOGGLE_ON.g, TOGGLE_ON.b, 1)
            row.toggle.knob:ClearAllPoints()
            row.toggle.knob:SetPoint("RIGHT", row.toggle, "RIGHT", -3, 0)
            row.toggle.knob:SetVertexColor(1, 1, 1, 1)
        else
            -- OFF: light gray track, white knob on left
            row.toggle:SetBackdropBorderColor(unpack(TOGGLE_OFF_BORDER))
            row.toggle.fill:SetVertexColor(unpack(TOGGLE_OFF_TRACK))
            row.toggle.knob:ClearAllPoints()
            row.toggle.knob:SetPoint("LEFT", row.toggle, "LEFT", 3, 0)
            row.toggle.knob:SetVertexColor(1, 1, 1, 1)
        end
    end

    row.toggle:SetScript("OnClick", function()
        setValue(not getValue())
        UpdateVisual()
    end)
    UpdateVisual()

    row:EnableMouse(true)
    row:SetScript("OnEnter", function()
        row.bg:SetVertexColor(unpack(BG_ROW_HOVER))
        if tooltip then
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:SetText(label, 1, 1, 1)
            GameTooltip:AddLine(tooltip, 0.7, 0.7, 0.7, true)
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", function()
        row.bg:SetVertexColor(0, 0, 0, 0)
        if tooltip then GameTooltip:Hide() end
    end)

    Style("toggle", row)
    return 36
end

function Config:CreateDualToggleRow(yOffset, label1, get1, set1, label2, get2, set2)
    label1 = L(label1); label2 = L(label2)
    local panel = self.quickPanel
    _rowIndex = _rowIndex + 1

    local row = CreateFrame("Frame", nil, panel.scrollChild)
    row:SetHeight(36)
    row:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -yOffset)
    row:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -14, -yOffset)

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetPoint("TOPLEFT", 6, 0)
    row.bg:SetPoint("BOTTOMRIGHT", -6, 0)
    row.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    row.bg:SetVertexColor(0, 0, 0, 0)

    row.divider = row:CreateTexture(nil, "ARTWORK")
    row.divider:SetHeight(1)
    row.divider:SetPoint("BOTTOMLEFT", 18, 0)
    row.divider:SetPoint("BOTTOMRIGHT", -18, 0)
    row.divider:SetColorTexture(unpack(DIVIDER))

    local halfW = (PANEL_WIDTH - SIDEBAR_WIDTH - 58) / 2

    local function MakeToggle(parent, xAnchor, anchorPoint, label, getValue, setValue)
        local lbl = parent:CreateFontString(nil, "OVERLAY")
        SF(lbl, FONT, 11, "")
        lbl:SetPoint("LEFT", parent, anchorPoint, xAnchor, 0)
        lbl:SetTextColor(unpack(TEXT_PRIMARY))
        lbl:SetText(label)

        local tog = CreateFrame("Button", nil, parent, "BackdropTemplate")
        tog:SetSize(40, 20)
        tog:SetPoint("LEFT", lbl, "LEFT", halfW - 50, 0)
        tog:SetBackdrop({edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})

        tog.fill = tog:CreateTexture(nil, "BACKGROUND")
        tog.fill:SetPoint("TOPLEFT", 1, -1)
        tog.fill:SetPoint("BOTTOMRIGHT", -1, 1)
        tog.fill:SetTexture("Interface\\Buttons\\WHITE8X8")

        tog.knob = tog:CreateTexture(nil, "OVERLAY")
        tog.knob:SetSize(14, 14)
        tog.knob:SetTexture("Interface\\Buttons\\WHITE8X8")

        local function Update()
            if getValue() then
                tog:SetBackdropBorderColor(TOGGLE_ON.r * 0.7, TOGGLE_ON.g * 0.7, TOGGLE_ON.b * 0.7, 0.55)
                tog.fill:SetVertexColor(TOGGLE_ON.r, TOGGLE_ON.g, TOGGLE_ON.b, 1)
                tog.knob:ClearAllPoints()
                tog.knob:SetPoint("RIGHT", tog, "RIGHT", -3, 0)
                tog.knob:SetVertexColor(1, 1, 1, 1)
            else
                tog:SetBackdropBorderColor(unpack(TOGGLE_OFF_BORDER))
                tog.fill:SetVertexColor(unpack(TOGGLE_OFF_TRACK))
                tog.knob:ClearAllPoints()
                tog.knob:SetPoint("LEFT", tog, "LEFT", 3, 0)
                tog.knob:SetVertexColor(1, 1, 1, 1)
            end
        end
        tog:SetScript("OnClick", function() setValue(not getValue()); Update() end)
        Update()
    end

    MakeToggle(row, 14, "LEFT", label1, get1, set1)
    if label2 and get2 and set2 then
        local sep = row:CreateTexture(nil, "ARTWORK")
        sep:SetSize(1, 20)
        sep:SetPoint("CENTER", row, "CENTER", 0, 0)
        sep:SetColorTexture(unpack(DIVIDER_MED))
        MakeToggle(row, halfW + 18, "LEFT", label2, get2, set2)
    end

    row:EnableMouse(true)
    row:SetScript("OnEnter", function() row.bg:SetVertexColor(unpack(BG_ROW_HOVER)) end)
    row:SetScript("OnLeave", function() row.bg:SetVertexColor(0, 0, 0, 0) end)

    Style("dual", row)
    return 36
end

function Config:CreateSliderRow(yOffset, label, getValue, setValue, minVal, maxVal, step, suffix)
    label = L(label)
    local panel = self.quickPanel
    _rowIndex = _rowIndex + 1

    local row = CreateFrame("Frame", nil, panel.scrollChild)
    row:SetHeight(50)
    row:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -yOffset)
    row:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -14, -yOffset)

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetPoint("TOPLEFT", 6, 0)
    row.bg:SetPoint("BOTTOMRIGHT", -6, 0)
    row.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    row.bg:SetVertexColor(0, 0, 0, 0)

    row.divider = row:CreateTexture(nil, "ARTWORK")
    row.divider:SetHeight(1)
    row.divider:SetPoint("BOTTOMLEFT", 18, 0)
    row.divider:SetPoint("BOTTOMRIGHT", -18, 0)
    row.divider:SetColorTexture(unpack(DIVIDER))

    -- Value display (accent colored)
    row.value = row:CreateFontString(nil, "OVERLAY")
    SF(row.value, FONT, 11, "")
    row.value:SetPoint("TOPRIGHT", -18, -8)
    row.value:SetJustifyH("RIGHT")
    row.value:SetWidth(120)
    row.value:SetWordWrap(false)
    row.value:SetTextColor(SLIDER_THUMB.r, SLIDER_THUMB.g, SLIDER_THUMB.b, 1)

    row.label = row:CreateFontString(nil, "OVERLAY")
    SF(row.label, FONT, 11, "")
    row.label:SetPoint("TOPLEFT", 18, -8)
    row.label:SetPoint("TOPRIGHT", row.value, "TOPLEFT", -8, 0)
    row.label:SetJustifyH("LEFT")
    row.label:SetWordWrap(false)
    row.label:SetTextColor(unpack(TEXT_PRIMARY))
    row.label:SetText(label)

    -- Thin track (2px — iOS style)
    row.track = row:CreateTexture(nil, "ARTWORK")
    row.track:SetHeight(2)
    row.track:ClearAllPoints()
    row.track:SetPoint("LEFT", row, "LEFT", 18, -8)
    row.track:SetPoint("RIGHT", row, "RIGHT", -18, -8)
    row.track:SetColorTexture(unpack(SLIDER_TRACK))

    -- Colored fill (coral/pink — inZOI style)
    row.fill = row:CreateTexture(nil, "OVERLAY", nil, 1)
    row.fill:SetHeight(2)
    row.fill:SetPoint("LEFT", row.track, "LEFT", 0, 0)
    row.fill:SetTexture("Interface\\Buttons\\WHITE8X8")
    row.fill:SetVertexColor(SLIDER_THUMB.r, SLIDER_THUMB.g, SLIDER_THUMB.b, 1)
    row.fill:SetWidth(1)

    row.slider = CreateFrame("Slider", nil, row, "OptionsSliderTemplate")
    row.slider:SetHeight(14)
    row.slider:ClearAllPoints()
    row.slider:SetPoint("LEFT", row.track, "LEFT", 0, 0)
    row.slider:SetPoint("RIGHT", row.track, "RIGHT", 0, 0)
    row.slider:SetOrientation("HORIZONTAL")
    row.slider:SetMinMaxValues(minVal, maxVal)
    row.slider:SetValueStep(step)
    row.slider:SetObeyStepOnDrag(true)
    row.slider.Low:SetText("")
    row.slider.High:SetText("")
    row.slider.Text:SetText("")
    -- Hide default slider graphics for our custom track
    if row.slider.NineSlice then row.slider.NineSlice:Hide() end
    for _, tex in ipairs({ row.slider:GetRegions() }) do
        if tex.GetTexture and tex:GetObjectType() == "Texture" then
            local t = tex:GetTexture()
            if t and tostring(t):find("UI%-SliderBar") then tex:SetAlpha(0) end
        end
    end

    -- Coral thumb (inZOI style)
    local thumb = row.slider:GetThumbTexture()
    if thumb then
        thumb:SetTexture("Interface\\Buttons\\WHITE8X8")
        thumb:SetSize(12, 12)
        thumb:SetVertexColor(SLIDER_THUMB.r, SLIDER_THUMB.g, SLIDER_THUMB.b, 1)
    end

    local function UpdateText(val)
        local d = step >= 1 and math.floor(val) or string.format("%.2f", val)
        row.value:SetText(d .. (suffix or ""))
        local pct = (val - minVal) / math.max(0.0001, (maxVal - minVal))
        local trackW = row.track:GetWidth()
        if trackW and trackW > 0 then
            row.fill:SetWidth(math.max(1, pct * trackW))
        end
    end

    local cur = getValue() or minVal
    row.slider:SetValue(cur)
    UpdateText(cur)

    row.slider:SetScript("OnValueChanged", function(_, value)
        value = math.floor(value / step + 0.5) * step
        setValue(value)
        UpdateText(value)
    end)

    row:SetScript("OnSizeChanged", function() UpdateText(row.slider:GetValue()) end)

    row:EnableMouse(true)
    row:SetScript("OnEnter", function() row.bg:SetVertexColor(unpack(BG_ROW_HOVER)) end)
    row:SetScript("OnLeave", function() row.bg:SetVertexColor(0, 0, 0, 0) end)

    Style("slider", row)
    return 52
end

-- Skin picker as a grid of preview cards. Returns the height consumed so the
-- caller can advance its running yOffset like the other row builders do.
function Config:CreateSkinGrid(yOffset)
    local panel = self.quickPanel
    local parent = panel.scrollChild

    local names = {}
    if EDM.Skins and EDM.Skins.GetSkinNames then
        for name in pairs(EDM.Skins:GetSkinNames()) do names[#names + 1] = name end
    end
    table.sort(names, EDM.Skins and EDM.Skins.NameOrder)
    if #names == 0 then names = { "Epic" } end

    -- Slightly taller than wide-ish: the preview now draws a title bar plus
    -- three bars, and needs the room for the texture to actually read.
    local CARD_W, CARD_H, GAP = 112, 76, 7
    -- Fit as many columns as the panel is wide instead of a fixed count, so
    -- the grid still looks right if the dialog width ever changes.
    local avail = (parent:GetWidth() or (PANEL_WIDTH - SIDEBAR_WIDTH - 30)) - 28
    local cols = math.max(3, math.floor((avail + GAP) / (CARD_W + GAP)))

    local cards = {}
    local current = (EDM.db and EDM.db.profile and EDM.db.profile.skin) or "Epic"

    for i, name in ipairs(names) do
        local skin = EDM.Skins and EDM.Skins.list and EDM.Skins.list[name]
        local row = math.floor((i - 1) / cols)
        local col = (i - 1) % cols

        local card = MakeSelectCard(parent, CARD_W, CARD_H, name, name == current, function(c)
            MarkCardSelected(c, cards)
            if EDM.db and EDM.db.profile then EDM.db.profile.skin = name end
            if EDM.Skins and EDM.Skins.Set then pcall(EDM.Skins.Set, EDM.Skins, name) end
            -- A skin rewrites bar height, fonts, colours and more. The sliders
            -- and dropdowns on this page were built before and kept showing the
            -- previous skin's values until another tab was visited. Rebuilt
            -- next frame, once this click has finished.
            C_Timer.After(0, function()
                local panel = Config.quickPanel
                if panel and panel.selectedTab and panel:IsShown() then Config:SelectTab(panel.selectedTab) end
            end)
        end)
        card:SetPoint("TOPLEFT", parent, "TOPLEFT",
            14 + col * (CARD_W + GAP), -(yOffset + row * (CARD_H + GAP)))
        PaintSkinPreview(card, skin, CARD_W)
        cards[#cards + 1] = card
    end

    local rows = math.ceil(#names / cols)
    return rows * (CARD_H + GAP) + 8
end

function Config:CreateDropdownRow(yOffset, label, getValue, setValue, options)
    label = L(label)
    -- Translate option display labels too (the keys stay as values)
    if type(options) == "table" then
        local translated = {}
        for k, v in pairs(options) do
            translated[k] = (type(v) == "string") and L(v) or v
        end
        options = translated
    end
    local panel = self.quickPanel
    _rowIndex = _rowIndex + 1

    local row = CreateFrame("Frame", nil, panel.scrollChild)
    row:SetHeight(38)
    row:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -yOffset)
    row:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -14, -yOffset)

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetPoint("TOPLEFT", 6, 0)
    row.bg:SetPoint("BOTTOMRIGHT", -6, 0)
    row.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    row.bg:SetVertexColor(0, 0, 0, 0)

    row.divider = row:CreateTexture(nil, "ARTWORK")
    row.divider:SetHeight(1)
    row.divider:SetPoint("BOTTOMLEFT", 18, 0)
    row.divider:SetPoint("BOTTOMRIGHT", -18, 0)
    row.divider:SetColorTexture(unpack(DIVIDER))

    row.dropdown = CreateFrame("Button", nil, row, "BackdropTemplate")
    row.dropdown:SetSize(200, 28)
    row.dropdown:SetPoint("RIGHT", -18, 0)

    row.label = row:CreateFontString(nil, "OVERLAY")
    SF(row.label, FONT, 11, "")
    row.label:SetPoint("LEFT", 18, 0)
    row.label:SetPoint("RIGHT", row.dropdown, "LEFT", -12, 0)
    row.label:SetJustifyH("LEFT")
    row.label:SetWordWrap(false)
    row.label:SetTextColor(unpack(TEXT_PRIMARY))
    row.label:SetText(label)
    row.dropdown:SetBackdrop({edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
    row.dropdown:SetBackdropBorderColor(unpack(DROPDOWN_BORDER))

    -- Clean fill (white card)
    row.dropdown.fill = row.dropdown:CreateTexture(nil, "BACKGROUND")
    row.dropdown.fill:SetPoint("TOPLEFT", 1, -1)
    row.dropdown.fill:SetPoint("BOTTOMRIGHT", -1, 1)
    row.dropdown.fill:SetTexture("Interface\\Buttons\\WHITE8X8")
    row.dropdown.fill:SetVertexColor(unpack(DROPDOWN_FILL))

    row.dropdown.text = row.dropdown:CreateFontString(nil, "OVERLAY")
    SF(row.dropdown.text, FONT, 10, "")
    row.dropdown.text:SetPoint("LEFT", 10, 0)
    row.dropdown.text:SetPoint("RIGHT", -22, 0)
    row.dropdown.text:SetJustifyH("LEFT")
    row.dropdown.text:SetTextColor(unpack(TEXT_PRIMARY))

    row.dropdown.arrow = row.dropdown:CreateFontString(nil, "OVERLAY")
    SF(row.dropdown.arrow, FONT, 10, "")
    row.dropdown.arrow:SetPoint("RIGHT", -8, 0)
    row.dropdown.arrow:SetTextColor(unpack(TEXT_SECONDARY))
    row.dropdown.arrow:SetText("v")

    local function UpdateText()
        local current = getValue()
        row.dropdown.text:SetText(options[current] or current or "Select...")
    end
    UpdateText()

    -- parent to panel, not scroll child — avoids clipping
    row.dropdown.menu = CreateFrame("Frame", nil, panel, "BackdropTemplate")
    row.dropdown.menu:SetWidth(200)
    row.dropdown.menu:SetFrameStrata("FULLSCREEN_DIALOG")
    row.dropdown.menu:SetFrameLevel(200)
    row.dropdown.menu:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
    row.dropdown.menu:SetBackdropColor(unpack(DROPDOWN_MENU_BG))
    row.dropdown.menu:SetBackdropBorderColor(unpack(DIVIDER_MED))
    row.dropdown.menu:Hide()

    local sortedKeys = {}
    local isArray = (#options > 0)
    if isArray then
        for i = 1, #options do sortedKeys[i] = i end
    else
        for k in pairs(options) do sortedKeys[#sortedKeys + 1] = k end
        table.sort(sortedKeys, function(a, b) return (options[a] or a) < (options[b] or b) end)
    end

    local menuHeight = 0
    for _, key in ipairs(sortedKeys) do
        local displayText = options[key]
        local btn = CreateFrame("Button", nil, row.dropdown.menu)
        btn:SetHeight(20)
        btn:SetPoint("TOPLEFT", 2, -menuHeight - 2)
        btn:SetPoint("TOPRIGHT", -2, -menuHeight - 2)

        btn.text = btn:CreateFontString(nil, "OVERLAY")
        SF(btn.text, FONT, 10, "")
        btn.text:SetPoint("LEFT", 8, 0)
        btn.text:SetText(displayText)
        btn.text:SetTextColor(unpack(TEXT_PRIMARY))

        btn.highlight = btn:CreateTexture(nil, "HIGHLIGHT")
        btn.highlight:SetAllPoints()
        btn.highlight:SetColorTexture(unpack(MENU_HIGHLIGHT))

        btn:SetScript("OnClick", function()
            -- Array options (sequential 1..N): the display text IS the
            -- meaningful value to store. Dict options (sparse keys, or
            -- non-numeric keys, e.g. FileDataIDs): the KEY is what we
            -- store. We use the isArray flag captured at build-time so
            -- numeric-keyed dicts (sound IDs) keep their keys.
            setValue(isArray and displayText or key)
            UpdateText()
            row.dropdown.menu:Hide()
            _activeDropdownMenu = nil
        end)
        menuHeight = menuHeight + 20
    end
    row.dropdown.menu:SetHeight(menuHeight + 4)

    row.dropdown:SetScript("OnClick", function()
        -- Close any other open dropdown first
        if _activeDropdownMenu and _activeDropdownMenu ~= row.dropdown.menu then
            _activeDropdownMenu:Hide()
        end
        if row.dropdown.menu:IsShown() then
            row.dropdown.menu:Hide()
            _activeDropdownMenu = nil
        else
            -- Position menu below the dropdown button using absolute coordinates
            row.dropdown.menu:ClearAllPoints()
            row.dropdown.menu:SetPoint("TOPLEFT", row.dropdown, "BOTTOMLEFT", 0, -2)
            row.dropdown.menu:SetWidth(row.dropdown:GetWidth())
            row.dropdown.menu:Show()
            _activeDropdownMenu = row.dropdown.menu
        end
    end)
    row.dropdown:SetScript("OnEnter", function(b)
        b:SetBackdropBorderColor(ACCENT.r, ACCENT.g, ACCENT.b, 0.60)
        b.fill:SetVertexColor(unpack(DROPDOWN_HOVER))
        row.bg:SetVertexColor(unpack(BG_ROW_HOVER))
    end)
    row.dropdown:SetScript("OnLeave", function(b)
        b:SetBackdropBorderColor(unpack(DROPDOWN_BORDER))
        b.fill:SetVertexColor(unpack(DROPDOWN_FILL))
        row.bg:SetVertexColor(0, 0, 0, 0)
    end)

    row:EnableMouse(true)
    row:SetScript("OnEnter", function() row.bg:SetVertexColor(unpack(BG_ROW_HOVER)) end)
    row:SetScript("OnLeave", function() row.bg:SetVertexColor(0, 0, 0, 0) end)

    Style("dropdown", row)
    return 38
end

function Config:CreateColorRow(yOffset, label, getValue, setValue)
    label = L(label)
    local panel = self.quickPanel
    _rowIndex = _rowIndex + 1

    local row = CreateFrame("Frame", nil, panel.scrollChild)
    row:SetHeight(36)
    row:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -yOffset)
    row:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -14, -yOffset)

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetPoint("TOPLEFT", 6, 0)
    row.bg:SetPoint("BOTTOMRIGHT", -6, 0)
    row.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    row.bg:SetVertexColor(0, 0, 0, 0)

    row.divider = row:CreateTexture(nil, "ARTWORK")
    row.divider:SetHeight(1)
    row.divider:SetPoint("BOTTOMLEFT", 18, 0)
    row.divider:SetPoint("BOTTOMRIGHT", -18, 0)
    row.divider:SetColorTexture(unpack(DIVIDER))

    -- Clean round-ish color swatch
    row.swatch = CreateFrame("Button", nil, row, "BackdropTemplate")
    row.swatch:SetSize(28, 28)
    row.swatch:SetPoint("RIGHT", -18, 0)

    row.label = row:CreateFontString(nil, "OVERLAY")
    SF(row.label, FONT, 11, "")
    row.label:SetPoint("LEFT", 18, 0)
    row.label:SetPoint("RIGHT", row.swatch, "LEFT", -12, 0)
    row.label:SetJustifyH("LEFT")
    row.label:SetWordWrap(false)
    row.label:SetTextColor(unpack(TEXT_PRIMARY))
    row.label:SetText(label)
    -- A light plate behind the swatch: dark colours now read as dark
    -- rather than as nothing, and a low alpha shows as a paler version of
    -- itself instead of vanishing into the panel.
    row.swatchPlate = row:CreateTexture(nil, "BACKGROUND")
    row.swatchPlate:SetPoint("TOPLEFT", row.swatch, "TOPLEFT", 1, -1)
    row.swatchPlate:SetPoint("BOTTOMRIGHT", row.swatch, "BOTTOMRIGHT", -1, 1)
    row.swatchPlate:SetColorTexture(0.66, 0.67, 0.70, 1)

    row.swatch:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
    row.swatch:SetBackdropBorderColor(unpack(DIVIDER_STRONG))

    local function UpdateSwatch()
        local c = getValue() or {r = 1, g = 1, b = 1, a = 1}
        row.swatch:SetBackdropColor(c.r or 1, c.g or 1, c.b or 1, c.a or 1)
    end
    UpdateSwatch()

    row.swatch:SetScript("OnEnter", function(b)
        b:SetBackdropBorderColor(ACCENT.r, ACCENT.g, ACCENT.b, 0.85)
        row.bg:SetVertexColor(unpack(BG_ROW_HOVER))
    end)
    row.swatch:SetScript("OnLeave", function(b)
        b:SetBackdropBorderColor(unpack(DIVIDER_STRONG))
        row.bg:SetVertexColor(0, 0, 0, 0)
    end)

    row:EnableMouse(true)
    row:SetScript("OnEnter", function() row.bg:SetVertexColor(unpack(BG_ROW_HOVER)) end)
    row:SetScript("OnLeave", function() row.bg:SetVertexColor(0, 0, 0, 0) end)

    row.swatch:SetScript("OnClick", function()
        local c = getValue() or {r = 1, g = 1, b = 1, a = 1}
        local info = {
            r = c.r or 1, g = c.g or 1, b = c.b or 1,
            opacity = c.a or 1,
            hasOpacity = true,
            swatchFunc = function()
                local r, g, b = ColorPickerFrame:GetColorRGB()
                local a = (ColorPickerFrame.GetColorAlpha and ColorPickerFrame:GetColorAlpha())
                           or (OpacitySliderFrame and (1 - OpacitySliderFrame:GetValue()))
                           or 1
                setValue({r = r, g = g, b = b, a = a})
                UpdateSwatch()
            end,
            cancelFunc = function(prev)
                setValue({r = prev.r, g = prev.g, b = prev.b, a = prev.opacity})
                UpdateSwatch()
            end,
        }
        if ColorPickerFrame.SetupColorPickerAndShow then
            -- Retail 10.2.5+
            ColorPickerFrame:SetupColorPickerAndShow(info)
        else
            -- Classic / older clients
            ColorPickerFrame.previousValues = {r = info.r, g = info.g, b = info.b, opacity = info.opacity}
            ColorPickerFrame.func = info.swatchFunc
            ColorPickerFrame.cancelFunc = info.cancelFunc
            ColorPickerFrame.opacityFunc = info.swatchFunc
            ColorPickerFrame.hasOpacity = info.hasOpacity
            ColorPickerFrame.opacity = 1 - (info.opacity or 1)
            ColorPickerFrame:SetColorRGB(info.r, info.g, info.b)
            ColorPickerFrame:Hide()
            ColorPickerFrame:Show()
        end
    end)

    Style("color", row)
    return 36
end

--- Tab: Appearance ---

-- A short grey note in place of controls that do nothing in the current
-- look. Returns its height.
function Config:CreateNoteRow(yOffset, text)
    local panel = self.quickPanel
    local row = CreateFrame("Frame", nil, panel.scrollChild)
    row:SetHeight(44)
    row:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -yOffset)
    row:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -14, -yOffset)
    local fs = row:CreateFontString(nil, "OVERLAY")
    SF(fs, FONT, 10, "")
    fs:SetPoint("TOPLEFT", 18, -6)
    fs:SetPoint("TOPRIGHT", -18, -6)
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    fs:SetWordWrap(true)
    fs:SetTextColor(unpack(TEXT_DIM))
    fs:SetText(L(text))
    return 44
end

-- Whether the rounded glass build is on. It covers every skin, and it
-- replaces the flat row background, the bar overlay and the bar border -- so
-- the controls for those do nothing while it is on.
local function GlassOn()
    return EDM.Nova and EDM.Nova.IsActive and EDM.Nova:IsActive()
end
local NOT_IN_GLASS = "Not used by the rounded glass frame. Turn off \"Rounded Glass Frame\" under Skin / Theme to use this."
-- The Epic artwork look (a panel, a title strip and a footer drawn from
-- finished graphics): its window background and edge are part of the art.
local function KitOn()
    return EDM.Nova and EDM.Nova.KitOn and EDM.Nova:KitOn()
end

function Config:BuildAppearanceTab()
    local y = 0
    local h, open

    -- ── Skin Picker (always visible at top) ──
    h, open = self:CreateSection(y, "skin", L("Skin / Theme"), true)
    y = y + h
    if open then
        -- A grid of preview cards rather than a dropdown. With 31 skins the
        -- dropdown covered half the dialog and showed nothing but names —
        -- "Bloodforge" or "Holo" tells you nothing about how it looks. Each
        -- card paints the skin's own window background, bars and accent, so
        -- you pick by eye. Same preview the setup wizard already used.
        y = y + self:CreateSkinGrid(y)
        -- The rounded glass build applies to every skin; this hands back the
        -- flat rectangular frames for anyone who prefers them.
        y = y + self:CreateToggleRow(y, "Rounded Glass Frame",
            "Rounded corners, soft shadow and pill bars for every skin",
            function() return not (EDM.db.profile.display and EDM.db.profile.display.flatFrame) end,
            function(v)
                EDM.db.profile.display = EDM.db.profile.display or {}
                EDM.db.profile.display.flatFrame = not v
                if EDM.UI then EDM.UI:ApplySettings() end
                -- This dialog follows the same switch; redraw it next frame,
                -- once this row's own click handler has finished.
                C_Timer.After(0, function() Config:RecolorPanel() end)
            end)
    end

    -- ── Bar Dimensions ──
    h, open = self:CreateSection(y, "bar_dim", L("Bar Size & Layout"), true)
    y = y + h
    if open then
        y = y + self:CreateSliderRow(y, "Bar Height",
            function() return EDM.db.profile.bars.height end,
            function(v) EDM.db.profile.bars.height = v; LivePreviewFull() end, 12, 32, 1, "px")
        y = y + self:CreateSliderRow(y, "Bar Spacing",
            function() return EDM.db.profile.bars.spacing end,
            function(v) EDM.db.profile.bars.spacing = v; LivePreviewFull() end, 0, 8, 1, "px")
        y = y + self:CreateSliderRow(y, "Icon Size",
            function() return EDM.db.profile.bars.iconSize or 0 end,
            function(v) EDM.db.profile.bars.iconSize = v; LivePreviewFull() end, 0, 32, 1, "px")
        y = y + self:CreateDropdownRow(y, "Growth Direction",
            function() return EDM.db.profile.bars.growDirection or "DOWN" end,
            function(v) EDM.db.profile.bars.growDirection = v; LivePreviewFull() end,
            {DOWN = "Top to Bottom", UP = "Bottom to Top"})
    end

    -- ── Texture & Overlay ──
    h, open = self:CreateSection(y, "bar_tex", L("Texture & Overlay"), true)
    y = y + h
    if open then
        y = y + self:CreateDropdownRow(y, "Bar Texture",
            function() return EDM.db.profile.bars.texture or "EDM Modern" end,
            function(v) EDM.db.profile.bars.texture = v; LivePreviewFull() end, {
                ["EDM Modern"] = "Modern", ["EDM Smooth"] = "Smooth", ["EDM Glossy"] = "Glossy",
                ["EDM Gradient"] = "Gradient", ["EDM Flat"] = "Flat", ["EDM Striped"] = "Striped",
                ["EDM Serenity"] = "Serenity", ["EDM Skyline"] = "Skyline",
                ["EDM Neon"] = "Neon Edge", ["EDM Carbon"] = "Carbon Fiber",
                ["EDM Aurora"] = "Aurora", ["EDM Ember"] = "Ember Glow",
                ["EDM Frost"] = "Frost", ["EDM Obsidian"] = "Obsidian",
                ["EDM Velvet"] = "Velvet", ["EDM Pixel"] = "Pixel Art",
                ["EDM Metallic"] = "Metallic", ["EDM Pulse"] = "Pulse",
                ["EDM Matte"] = "Matte", ["EDM Runic"] = "Runic",
                ["Blizzard"] = "Blizzard Default", ["Blizzard Raid Bar"] = "Blizzard Raid",
                ["Blizzard Character Skills"] = "Blizzard Skills", ["Blizzard Party"] = "Blizzard Party",
                ["Solid"] = "Solid (Flat Color)",
            })
        if GlassOn() then
            y = y + self:CreateNoteRow(y, NOT_IN_GLASS)
        else
            y = y + self:CreateDropdownRow(y, "Bar Overlay",
                function() return EDM.db.profile.bars.barOverlay or "glossy" end,
                function(v) EDM.db.profile.bars.barOverlay = v; LivePreviewFull() end,
                {none = "None", glossy = "Glossy Shine", shadow = "Shadow Gradient", gradient = "Top-Down Gradient"})
        end
    end

    -- ── Font ──
    h, open = self:CreateSection(y, "bar_font", L("Font"), true)
    y = y + h
    if open then
        y = y + self:CreateDropdownRow(y, "Font Face",
            function() return EDM.db.profile.bars.font or C.DEFAULT_FONT_NAME end,
            function(v)
                EDM.db.profile.bars.font = v
                LivePreviewFull()
                StaticPopup_Show("EDM_FONT_RELOAD")
            end,
            GetFontOptions())
        y = y + self:CreateSliderRow(y, "Name Font Size",
            function() return EDM.db.profile.bars.fontSize end,
            function(v) EDM.db.profile.bars.fontSize = v; LivePreviewFull() end, 8, 18, 1, "pt")
        y = y + self:CreateSliderRow(y, "Value Font Size",
            function() return EDM.db.profile.bars.valueFontSize or (EDM.db.profile.bars.fontSize - 1) end,
            function(v) EDM.db.profile.bars.valueFontSize = v; LivePreviewFull() end, 7, 16, 1, "pt")
        y = y + self:CreateDropdownRow(y, "Font Style",
            function() return EDM.db.profile.bars.fontFlags or "OUTLINE" end,
            function(v)
                EDM.db.profile.bars.fontFlags = v
                LivePreviewFull()
                StaticPopup_Show("EDM_FONT_RELOAD")
            end, {
                ["OUTLINE"] = "Outline", ["THICKOUTLINE"] = "Thick Outline",
                [""] = "No Outline", ["MONOCHROME,OUTLINE"] = "Monochrome",
            })
    end

    -- ── Visibility Toggles (compact dual rows) ──
    h, open = self:CreateSection(y, "bar_vis", L("Bar Content"), true)
    y = y + h
    if open then
        y = y + self:CreateDualToggleRow(y, "Show Rank",
            function() return EDM.db.profile.bars.showRank end,
            function(v) EDM.db.profile.bars.showRank = v; LivePreviewFull() end,
            "Show Percent",
            function() return EDM.db.profile.bars.showPercent end,
            function(v) EDM.db.profile.bars.showPercent = v; LivePreviewFull() end)
        y = y + self:CreateDualToggleRow(y, "Show Total",
            function() return EDM.db.profile.bars.showValue end,
            function(v) EDM.db.profile.bars.showValue = v; LivePreviewFull() end,
            "Show DPS",
            function() return EDM.db.profile.bars.showPerSecond ~= false end,
            function(v) EDM.db.profile.bars.showPerSecond = v; LivePreviewFull() end)
        y = y + self:CreateToggleRow(y, "Show Icon", nil,
            function() return EDM.db.profile.bars.showIcon end,
            function(v) EDM.db.profile.bars.showIcon = v; LivePreviewFull() end)
        y = y + self:CreateToggleRow(y, "Show Column Header", nil,
            function() return EDM.db.profile.bars.showColumnHeader ~= false end,
            function(v) EDM.db.profile.bars.showColumnHeader = v; LivePreviewFull() end)
        -- Percent type, as in the reference: share of the total (1, default)
        -- or relative to the top player (2). String keys here so the dropdown
        -- stores the key; the stored value stays the reference's 1 / 2.
        y = y + self:CreateDropdownRow(y, "Percent Type",
            function() return (EDM.db.profile.display.percentType == 2) and "top" or "total" end,
            function(v) EDM.db.profile.display.percentType = (v == "top") and 2 or 1; LivePreviewFull() end,
            { total = "Relative to Total", top = "Relative to Top Player" })
        -- Decimals on abbreviated numbers (1.2K / 1.23M). Applies in combat
        -- as well as after it; stored as the number itself, dropdown keys
        -- are strings.
        y = y + self:CreateDropdownRow(y, "Decimal Places",
            function() return tostring(EDM.Utils.GetDecimals()) end,
            function(v) EDM.db.profile.display.numberDecimals = tonumber(v) or 1; LivePreviewFull() end,
            { ["0"] = "0  (1K)", ["1"] = "1  (1.2K)", ["2"] = "2  (1.23K)" })
        y = y + self:CreateToggleRow(y, "My Bar First", "Always show your bar at the top",
            function() return EDM.db.profile.bars.myBarFirst end,
            function(v) EDM.db.profile.bars.myBarFirst = v; LivePreviewFull() end)
        y = y + self:CreateDualToggleRow(y, "Highlight Top Rank",
            function() return EDM.db.profile.bars.highlightTopRank ~= false end,
            function(v) EDM.db.profile.bars.highlightTopRank = v; LivePreviewFull() end,
            "Pulse Top Rank",
            function() return EDM.db.profile.bars.pulseTopRank ~= false end,
            function(v) EDM.db.profile.bars.pulseTopRank = v; LivePreviewFull() end)
        y = y + self:CreateDualToggleRow(y, "Zebra Stripes",
            function() return EDM.db.profile.bars.zebraStripes ~= false end,
            function(v) EDM.db.profile.bars.zebraStripes = v; LivePreviewFull() end,
            "Empty State Hint",
            function() return EDM.db.profile.display.emptyState ~= false end,
            function(v) EDM.db.profile.display.emptyState = v; LivePreviewFull() end)
    end

    -- ── Colors (compact) ──
    h, open = self:CreateSection(y, "colors", L("Colors"), true)
    y = y + h
    if open then
        y = y + self:CreateDualToggleRow(y, "Class Color Bars",
            function() return EDM.db.profile.colors.classColorBars ~= false end,
            function(v) EDM.db.profile.colors.classColorBars = v; LivePreviewFull() end,
            "Class Color Text",
            function() return EDM.db.profile.colors.classColorText end,
            function(v) EDM.db.profile.colors.classColorText = v; EDM.db.profile.bars.classColorText = v; LivePreviewFull() end)
        y = y + self:CreateDualToggleRow(y, "Class Color BG",
            function() return EDM.db.profile.colors.classColorBackground end,
            function(v) EDM.db.profile.colors.classColorBackground = v; EDM.db.profile.bars.classColorBackground = v; LivePreviewFull() end,
            "Text Shadow",
            function() return EDM.db.profile.bars.textShadow ~= false end,
            function(v) EDM.db.profile.bars.textShadow = v; LivePreviewFull() end)
        y = y + self:CreateToggleRow(y, "Color by Spell School", "Bar color from the actor's dominant damage school",
            function() return EDM.db.profile.display.colorBySchool end,
            function(v) EDM.db.profile.display.colorBySchool = v; LivePreviewFull() end)
        y = y + self:CreateColorRow(y, "Bar Fill Color",
            function() return EDM.db.profile.bars.barColor end,
            function(v) EDM.db.profile.bars.barColor = v; LivePreviewFull() end)
        if not GlassOn() then
            y = y + self:CreateColorRow(y, "Bar Background",
                function() return EDM.db.profile.bars.barBackgroundColor or {r=0.03,g=0.03,b=0.04,a=0.90} end,
                function(v) EDM.db.profile.bars.barBackgroundColor = v; LivePreviewFull() end)
        end
        y = y + self:CreateColorRow(y, "Name Text Color",
            function() return EDM.db.profile.bars.nameTextColor or {r=1,g=1,b=1,a=1} end,
            function(v) EDM.db.profile.bars.nameTextColor = v; LivePreviewFull() end)
        y = y + self:CreateColorRow(y, "Value Text Color",
            function() return EDM.db.profile.bars.valueTextColor or {r=0.90,g=0.92,b=0.95,a=1} end,
            function(v) EDM.db.profile.bars.valueTextColor = v; LivePreviewFull() end)
    end

    -- ── Rank Colors ──
    h, open = self:CreateSection(y, "rank_colors", L("Rank Colors"), true)
    y = y + h
    if open then
        y = y + self:CreateToggleRow(y, "Use Rank Colors", "Gold/Silver/Bronze for top 3",
            function() return EDM.db.profile.colors.useRankColors end,
            function(v) EDM.db.profile.colors.useRankColors = v; LivePreviewFull() end)
        y = y + self:CreateColorRow(y, "#1 Gold",
            function() local rc = EDM.db.profile.colors.rankColors; return rc and rc[1] or {r=1,g=0.84,b=0} end,
            function(v) EDM.db.profile.colors.rankColors = EDM.db.profile.colors.rankColors or {}; EDM.db.profile.colors.rankColors[1] = v; LivePreviewFull() end)
        y = y + self:CreateColorRow(y, "#2 Silver",
            function() local rc = EDM.db.profile.colors.rankColors; return rc and rc[2] or {r=0.75,g=0.75,b=0.75} end,
            function(v) EDM.db.profile.colors.rankColors = EDM.db.profile.colors.rankColors or {}; EDM.db.profile.colors.rankColors[2] = v; LivePreviewFull() end)
        y = y + self:CreateColorRow(y, "#3 Bronze",
            function() local rc = EDM.db.profile.colors.rankColors; return rc and rc[3] or {r=0.80,g=0.50,b=0.20} end,
            function(v) EDM.db.profile.colors.rankColors = EDM.db.profile.colors.rankColors or {}; EDM.db.profile.colors.rankColors[3] = v; LivePreviewFull() end)
    end

    -- ── Self Highlight ──
    h, open = self:CreateSection(y, "self_hl", L("Self Highlight"), true)
    y = y + h
    if open then
        y = y + self:CreateToggleRow(y, "Highlight Self", "Highlight your own bar",
            function() return EDM.db.profile.display.highlightSelf end,
            function(v) EDM.db.profile.display.highlightSelf = v; LivePreviewFull() end)
        y = y + self:CreateColorRow(y, "Highlight Color",
            function() return EDM.db.profile.colors.selfHighlightColor or {r=1,g=1,b=1,a=0.15} end,
            function(v) EDM.db.profile.colors.selfHighlightColor = v; LivePreviewFull() end)
        y = y + self:CreateToggleRow(y, "Show Nicknames", "Show NickTag / TRP3 nicknames instead of character names",
            function() return EDM.db.profile.display.useNicknames ~= false end,
            function(v)
                EDM.db.profile.display.useNicknames = v
                if EDM.Utils then EDM.Utils.ClearNicknameCache() end
                LivePreviewFull()
            end)
        -- "Remove Realm Name", wording and default (on) as in the reference,
        -- which calls it the last name on Forever: names carry one there.
        y = y + self:CreateToggleRow(y,
            EDM.isForever and "Remove Last Name" or "Remove Realm Name",
            EDM.isForever and "When enabled, the character last name isn't displayed."
                or "When enabled, the character realm name isn't displayed.",
            function() return EDM.db.profile.display.removeRealm ~= false end,
            function(v)
                EDM.db.profile.display.removeRealm = v
                if EDM.Utils then EDM.Utils.ClearNicknameCache() end
                LivePreviewFull()
            end)
    end

    -- ── Bar Border ──
    h, open = self:CreateSection(y, "bar_border", L("Bar Border"), true)
    y = y + h
    if open and GlassOn() then
        y = y + self:CreateNoteRow(y, NOT_IN_GLASS)
    elseif open then
        y = y + self:CreateToggleRow(y, "Show Bar Border", nil,
            function() return EDM.db.profile.bars.showBarBorder end,
            function(v) EDM.db.profile.bars.showBarBorder = v; LivePreviewFull() end)
        y = y + self:CreateColorRow(y, "Border Color",
            function() return EDM.db.profile.bars.barBorderColor or {r=0.15,g=0.15,b=0.20,a=0.6} end,
            function(v) EDM.db.profile.bars.barBorderColor = v; LivePreviewFull() end)
        y = y + self:CreateSliderRow(y, "Border Thickness",
            function() return EDM.db.profile.bars.barBorderThickness or 1 end,
            function(v) EDM.db.profile.bars.barBorderThickness = v; LivePreviewFull() end, 1, 3, 1, "px")
    end

    -- ── Effects & Animation ──
    h, open = self:CreateSection(y, "effects", L("Effects & Animation"), true)
    y = y + h
    if open then
        y = y + self:CreateDualToggleRow(y, "Glow on Hover",
            function() return EDM.db.profile.bars.glowOnHover ~= false end,
            function(v) EDM.db.profile.bars.glowOnHover = v; LivePreview() end,
            "Flash on Crit",
            function() return EDM.db.profile.bars.flashOnCrit end,
            function(v) EDM.db.profile.bars.flashOnCrit = v end)
        y = y + self:CreateDualToggleRow(y, "Animation",
            function() return EDM.db.profile.bars.animation end,
            function(v) EDM.db.profile.bars.animation = v end,
            "Bar Fade-In",
            function() return EDM.db.profile.bars.fadeInBars ~= false end,
            function(v) EDM.db.profile.bars.fadeInBars = v end)
        y = y + self:CreateSliderRow(y, "Animation Speed",
            function() return EDM.db.profile.bars.animationSpeed end,
            function(v) EDM.db.profile.bars.animationSpeed = v end, 0.1, 1.0, 0.05, "s")
        y = y + self:CreateToggleRow(y, "Spark Effect", "Glowing spark at bar edge",
            function() return EDM.db.profile.bars.showSpark ~= false end,
            function(v) EDM.db.profile.bars.showSpark = v end)
    end

    self.quickPanel.scrollChild:SetHeight(y + 20)
end

--- Tab: Window ---

function Config:BuildWindowTab()
    local y = 0
    local h, open

    -- ── Size & Position ──
    h, open = self:CreateSection(y, "win_size", L("Size & Position"), true)
    y = y + h
    if open then
        -- Route through SetAllWindowSize so the value also lands in each
        -- window's saved geometry. Writing profile.window alone would be
        -- ignored: a window that was ever dragged to size keeps its own size.
        y = y + self:CreateSliderRow(y, "Width",
            function() return EDM.db.profile.window.width end,
            function(v)
                if EDM.UI and EDM.UI.SetAllWindowSize then
                    EDM.UI:SetAllWindowSize(v, EDM.db.profile.window.height or 200)
                else
                    EDM.db.profile.window.width = v
                end
                LivePreview()
            end, 150, 600, 5, "px")
        y = y + self:CreateSliderRow(y, "Height",
            function() return EDM.db.profile.window.height end,
            function(v)
                if EDM.UI and EDM.UI.SetAllWindowSize then
                    EDM.UI:SetAllWindowSize(EDM.db.profile.window.width or 300, v)
                else
                    EDM.db.profile.window.height = v
                end
                LivePreview()
            end, 100, 800, 5, "px")
        y = y + self:CreateSliderRow(y, "Scale",
            function() return EDM.db.profile.window.scale end,
            function(v) EDM.db.profile.window.scale = v; LivePreview() end, 0.5, 2.0, 0.05, "x")
        y = y + self:CreateSliderRow(y, "Opacity",
            function() return EDM.db.profile.window.opacity end,
            function(v) EDM.db.profile.window.opacity = v; LivePreview() end, 0.2, 1.0, 0.05, "")
    end

    -- ── Window Background ──
    h, open = self:CreateSection(y, "win_bg", L("Window Background"), true)
    y = y + h
    if open then
        y = y + self:CreateToggleRow(y, "Show Background", nil,
            function() return EDM.db.profile.window.showBackground end,
            function(v) EDM.db.profile.window.showBackground = v; LivePreview() end)
        -- (A "Row Area Color" row used to sit here: saved, never read.)
        if KitOn() then
            y = y + self:CreateNoteRow(y, NOT_IN_GLASS)
        else
            y = y + self:CreateColorRow(y, "Background Color",
                function() return EDM.db.profile.window.backgroundColor end,
                function(v) EDM.db.profile.window.backgroundColor = v; LivePreview() end)
        end
    end

    -- ── Window Border ──
    h, open = self:CreateSection(y, "win_border", L("Window Border"), true)
    y = y + h
    if open and KitOn() then
        -- the edge is part of the panel artwork
        y = y + self:CreateNoteRow(y, NOT_IN_GLASS)
    elseif open then
        y = y + self:CreateToggleRow(y, "Show Border", nil,
            function() return EDM.db.profile.window.showBorder ~= false end,
            function(v) EDM.db.profile.window.showBorder = v; LivePreview() end)
        y = y + self:CreateColorRow(y, "Border Color",
            function() return EDM.db.profile.window.borderColor end,
            function(v) EDM.db.profile.window.borderColor = v; LivePreview() end)
        -- the glass draws a one pixel edge whatever this says
        if not GlassOn() then
            y = y + self:CreateSliderRow(y, "Border Thickness",
                function() return EDM.db.profile.window.borderThickness or 1 end,
                function(v) EDM.db.profile.window.borderThickness = v; LivePreview() end, 1, 4, 1, "px")
        end
    end

    -- ── Title Bar ──
    h, open = self:CreateSection(y, "titlebar", L("Title Bar"), true)
    y = y + h
    if open then
        y = y + self:CreateToggleRow(y, "Show Title Bar", nil,
            function() return EDM.db.profile.titleBar.show ~= false end,
            function(v) EDM.db.profile.titleBar.show = v; LivePreview() end)
        y = y + self:CreateSliderRow(y, "Height",
            function() return EDM.db.profile.titleBar.height or 22 end,
            function(v) EDM.db.profile.titleBar.height = v; LivePreview() end, 16, 32, 1, "px")
        -- the glass replaces the title strip's own fill, and with it this colour
        if not GlassOn() then
            y = y + self:CreateColorRow(y, "Title Bar Color",
                function() return EDM.db.profile.titleBar.color or {r=0.10,g=0.10,b=0.13,a=0.98} end,
                function(v) EDM.db.profile.titleBar.color = v; LivePreview() end)
        end
        y = y + self:CreateColorRow(y, "Font Color",
            function() return EDM.db.profile.titleBar.fontColor or {r=0.80,g=0.82,b=0.88,a=1} end,
            function(v) EDM.db.profile.titleBar.fontColor = v; LivePreview() end)
        y = y + self:CreateDropdownRow(y, "Font",
            function() return EDM.db.profile.titleBar.font or C.DEFAULT_FONT_NAME end,
            function(v) EDM.db.profile.titleBar.font = v; LivePreview() end,
            GetFontOptions())
        y = y + self:CreateSliderRow(y, "Font Size",
            function() return EDM.db.profile.titleBar.fontSize or 10 end,
            function(v) EDM.db.profile.titleBar.fontSize = v; LivePreview() end, 8, 16, 1, "pt")
        -- the line along the top edge is hidden by the glass; "Accent Color"
        -- below still sets the glow of your row and of the mouse-over
        if not GlassOn() then
            y = y + self:CreateDualToggleRow(y, "Accent Line",
                function() return EDM.db.profile.titleBar.showAccentLine ~= false end,
                function(v) EDM.db.profile.titleBar.showAccentLine = v; LivePreview() end,
                nil, nil, nil)
        end
        y = y + self:CreateColorRow(y, "Accent Color",
            function() return EDM.db.profile.titleBar.accentColor or {r=0.35,g=0.65,b=1.0,a=0.4} end,
            function(v) EDM.db.profile.titleBar.accentColor = v; LivePreview() end)
        y = y + self:CreateSliderRow(y, "Button Size",
            function() return EDM.db.profile.titleBar.buttonSize or 16 end,
            function(v) EDM.db.profile.titleBar.buttonSize = v; LivePreview() end, 12, 24, 1, "px")
    end

    -- ── Title Bar Buttons ──
    -- One switch per button, like the reference's "Buttons shown". A hidden
    -- button closes up the row; everything is on by default.
    h, open = self:CreateSection(y, "titlebar_buttons", L("Buttons shown"), true)
    y = y + h
    if open then
        local function shownGet(key)
            return function()
                local s = EDM.db.profile.titleBar.shownButtons
                return not (s and s[key] == false)
            end
        end
        local function shownSet(key)
            return function(v)
                local tb = EDM.db.profile.titleBar
                tb.shownButtons = tb.shownButtons or {}
                tb.shownButtons[key] = v
                LivePreview()
            end
        end
        y = y + self:CreateDualToggleRow(y, "Report to Chat", shownGet("report"), shownSet("report"),
            "Reset Data", shownGet("reset"), shownSet("reset"))
        y = y + self:CreateDualToggleRow(y, "Graph", shownGet("graph"), shownSet("graph"),
            "Settings", shownGet("settings"), shownSet("settings"))
        y = y + self:CreateDualToggleRow(y, "New Window", shownGet("newWindow"), shownSet("newWindow"),
            "CLOSE", shownGet("close"), shownSet("close"))
    end

    -- ── Status Bar ──
    h, open = self:CreateSection(y, "statusbar", L("Status Bar"), true)
    y = y + h
    if open then
        y = y + self:CreateToggleRow(y, "Show Status Bar", nil,
            function() return EDM.db.profile.statusBar.show ~= false end,
            function(v) EDM.db.profile.statusBar.show = v; LivePreview() end)
        y = y + self:CreateSliderRow(y, "Height",
            function() return EDM.db.profile.statusBar.height or 14 end,
            function(v) EDM.db.profile.statusBar.height = v; LivePreview() end, 10, 24, 1, "px")
        if not GlassOn() then
            y = y + self:CreateColorRow(y, "Background Color",
                function() return EDM.db.profile.statusBar.color or {r=0.05,g=0.05,b=0.07,a=0.92} end,
                function(v) EDM.db.profile.statusBar.color = v; LivePreview() end)
        end
        y = y + self:CreateColorRow(y, "Font Color",
            function() return EDM.db.profile.statusBar.fontColor or {r=0.45,g=0.50,b=0.58,a=1} end,
            function(v) EDM.db.profile.statusBar.fontColor = v; LivePreview() end)
        y = y + self:CreateSliderRow(y, "Font Size",
            function() return EDM.db.profile.statusBar.fontSize or 8 end,
            function(v) EDM.db.profile.statusBar.fontSize = v; LivePreview() end, 7, 14, 1, "pt")
    end

    -- ── Behavior ──
    h, open = self:CreateSection(y, "win_behavior", L("Behavior"), true)
    y = y + h
    if open then
        y = y + self:CreateDualToggleRow(y, "Click Through",
            function() return EDM.db.profile.window.clickThrough end,
            function(v) EDM.db.profile.window.clickThrough = v; LivePreview() end,
            "Click Through Combat",
            function() return EDM.db.profile.window.clickThroughInCombat end,
            function(v) EDM.db.profile.window.clickThroughInCombat = v; LivePreview() end)
    end

    self.quickPanel.scrollChild:SetHeight(y + 20)
end

--- Tab: Settings ---

function Config:BuildSettingsTab()
    local y = 0
    local h, open

    -- ── General ──
    h, open = self:CreateSection(y, "general", L("General"), true)
    y = y + h
    if open then
        if not EDM.useMeterAPI then
            -- Merge Pet Damage toggle (combat-log clients only — C_DamageMeter always merges, and Core_Retail forces it on)
            y = y + self:CreateDualToggleRow(y, "Lock Window",
                function() return EDM.db.profile.locked end,
                function(v) EDM.db.profile.locked = v; if EDM.UI then EDM.UI:SetLocked(v) end end,
                "Minimap Icon",
                function() return not EDM.db.profile.minimap.hide end,
                function(v)
                    EDM.db.profile.minimap.hide = not v
                    local LDBIcon = LibStub and LibStub("LibDBIcon-1.0", true)
                    if LDBIcon then if not v then LDBIcon:Hide("EpicDamageMeter") else LDBIcon:Show("EpicDamageMeter") end end
                end)
            y = y + self:CreateToggleRow(y, "Merge Pet Damage", nil,
                function() return EDM.db.profile.combat.mergePlayerPets end,
                function(v) EDM.db.profile.combat.mergePlayerPets = v; LiveRefresh() end)
        else
            y = y + self:CreateDualToggleRow(y, "Lock Window",
                function() return EDM.db.profile.locked end,
                function(v) EDM.db.profile.locked = v; if EDM.UI then EDM.UI:SetLocked(v) end end,
                "Minimap Icon",
                function() return not EDM.db.profile.minimap.hide end,
                function(v)
                    EDM.db.profile.minimap.hide = not v
                    local LDBIcon = LibStub and LibStub("LibDBIcon-1.0", true)
                    if LDBIcon then if not v then LDBIcon:Hide("EpicDamageMeter") else LDBIcon:Show("EpicDamageMeter") end end
                end)
        end

        -- Start hidden: keep the meter hidden on login, reveal via key binding.
        -- Bind a key under ESC > Options > Keybindings > AddOns > Epic Damage Meter.
        y = y + self:CreateToggleRow(y, "Start Hidden", "Stay hidden on login \226\128\148 show via keybind",
            function() return EDM.db.profile.startHidden end,
            function(v)
                EDM.db.profile.startHidden = v
                if EDM.Core then
                    if v then EDM.Core:HideWindow() else EDM.Core:ShowWindow() end
                end
            end)
    end

    -- ── Combat ──
    h, open = self:CreateSection(y, "combat", L("Combat"), true)
    y = y + h
    if open then
        y = y + self:CreateToggleRow(y, "Auto New Segment", "New segment when re-entering combat",
            function() return EDM.db.profile.combat.resetOnCombat end,
            function(v) EDM.db.profile.combat.resetOnCombat = v end)
        y = y + self:CreateToggleRow(y, "Keep Data on Reload", "Restore segments after /reload or relog",
            function() return EDM.db.profile.combat.persistData ~= false end,
            function(v) EDM.db.profile.combat.persistData = v end)
        y = y + self:CreateToggleRow(y, "DPS over Activity Time", "Divide by each player's active time, not total fight length",
            function() return EDM.db.profile.display.useActivityTime end,
            function(v) EDM.db.profile.display.useActivityTime = v; if EDM.UI then EDM.UI:Refresh() end end)
        y = y + self:CreateSliderRow(y, "Segment Gap (seconds OOC)",
            function() return EDM.db.profile.combat.combatTimeout or 3 end,
            function(v) EDM.db.profile.combat.combatTimeout = v end, 1, 30, 1, "s")
        y = y + self:CreateSliderRow(y, "Max Segments",
            function() return EDM.db.profile.combat.maxSegments end,
            function(v) EDM.db.profile.combat.maxSegments = v end, 5, 50, 1, "")
        y = y + self:CreateSliderRow(y, "Min Combat Time",
            function() return EDM.db.profile.combat.minCombatTime end,
            function(v) EDM.db.profile.combat.minCombatTime = v end, 1, 30, 1, "s")
        -- (A "Keep Data" slider used to sit here: saved, never read. Saved
        -- fights are kept for seven days, see Database:LoadSegments.)
    end

    -- ── Sound cues ──
    h, open = self:CreateSection(y, "sounds", L("Sound"), true)
    y = y + h
    if open then
        -- Guarded: the sound module is optional and simply absent on an
        -- install that never shipped it.
        local function sp()
            local p = EDM.db and EDM.db.profile
            if p and not p.sounds then p.sounds = { enabled = true, events = {} } end
            return p and p.sounds
        end
        local function evt(key, default)
            local s = sp()
            if not s or not s.events then return default end
            local v = s.events[key]
            if v == nil then return default end
            return v
        end
        local function setEvt(key, v)
            local s = sp(); if not s then return end
            s.events = s.events or {}
            s.events[key] = v
            -- Play it once on enable so you hear what you just switched on.
            if v and EDM.Sounds and EDM.Sounds.Preview then
                pcall(EDM.Sounds.Preview, EDM.Sounds, key)
            end
        end

        y = y + self:CreateToggleRow(y, "Enable Sounds", "Master switch for every sound cue",
            function() local s = sp(); return s and s.enabled ~= false end,
            function(v) local s = sp(); if s then s.enabled = v end end)
        y = y + self:CreateToggleRow(y, "Boss Kill Sound", "Play a cue when a boss encounter is defeated",
            function() return evt("boss_kill", true) end,
            function(v) setEvt("boss_kill", v) end)
        y = y + self:CreateToggleRow(y, "Wipe Sound", "Play a different cue when the encounter is lost",
            function() return evt("boss_wipe", true) end,
            function(v) setEvt("boss_wipe", v) end)
        y = y + self:CreateToggleRow(y, "Combat Start Sound", nil,
            function() return evt("combat_start", false) end,
            function(v) setEvt("combat_start", v) end)
        y = y + self:CreateToggleRow(y, "Combat End Sound", nil,
            function() return evt("combat_end", false) end,
            function(v) setEvt("combat_end", v) end)
    end

    -- ── Display ──
    h, open = self:CreateSection(y, "display", L("Display"), true)
    y = y + h
    if open then
        y = y + self:CreateDropdownRow(y, "Number Format",
            function() return EDM.db.profile.display.numberFormat end,
            function(v) EDM.db.profile.display.numberFormat = v; LiveRefresh() end,
            {SHORT = "Short (1.2K)", FULL = "Full (1234567)", COMMA = "Comma (1,234,567)"})
        y = y + self:CreateSliderRow(y, "Refresh Rate",
            function() return EDM.db.profile.display.refreshRate end,
            function(v)
                -- Retail redraws from the game's own meter and runs as fast as
                -- 0.1 s (its default is 0.3); the combat-log clients redraw
                -- from our data and stop at 0.5. The slider used to start at
                -- 0.5 everywhere, so Retail's default could not be set again.
                local lo = EDM.useMeterAPI and 0.1 or 0.5
                if v < lo then v = lo end
                EDM.db.profile.display.refreshRate = v
                if EDM.Core then EDM.Core:StartUpdateTimer() end
            end, EDM.useMeterAPI and 0.1 or 0.5, 2.0, 0.1, "s")
        y = y + self:CreateSliderRow(y, "Max Bars",
            function() return EDM.db.profile.display.maxBars end,
            function(v) EDM.db.profile.display.maxBars = v; LiveRefresh() end, 5, 50, 1, "")
        y = y + self:CreateDualToggleRow(y, "Auto-Switch Role",
            function() return EDM.db.profile.display.autoSwitchRole end,
            function(v) EDM.db.profile.display.autoSwitchRole = v end,
            "Show Current DPS",
            function() return EDM.db.profile.display.showCurrentDPS ~= false end,
            function(v) EDM.db.profile.display.showCurrentDPS = v end)
        y = y + self:CreateToggleRow(y, "Show Fight Duration", nil,
            function() return EDM.db.profile.display.showDuration ~= false end,
            function(v) EDM.db.profile.display.showDuration = v; LiveRefresh() end)
    end

    -- ── Visibility ──
    h, open = self:CreateSection(y, "visibility", L("Visibility"), true)
    y = y + h
    if open then
        -- Combat behavior dropdown (replaces 4 overlapping toggles)
        -- This is a list of plain strings, so the dropdown hands the setter
        -- the TRANSLATED label of the entry. The setter compared it with the
        -- English text, which only matched on an English client: on the
        -- other five languages every choice fell through to "Always
        -- Visible". Both the English name and its translation are accepted.
        local BEHAVIORS = { "Always Visible", "Show Only in Combat", "Auto-Show in Combat",
                            "Auto-Hide OOC", "Hide in Combat", "Fade Out of Combat", "Combat Alpha" }
        y = y + self:CreateDropdownRow(y, "Combat Behavior",
            function()
                local vis = EDM.db.profile.visibility
                local name
                if vis.hideInCombat then name = "Hide in Combat"
                elseif vis.autoShow and vis.autoHide then name = "Show Only in Combat"
                elseif vis.autoShow then name = "Auto-Show in Combat"
                elseif vis.autoHide then name = "Auto-Hide OOC"
                elseif vis.combatAlpha then name = "Combat Alpha"
                elseif vis.fadeOutOfCombat then name = "Fade Out of Combat"
                else name = "Always Visible" end
                return L(name)
            end,
            function(v)
                for _, name in ipairs(BEHAVIORS) do
                    if v == name or v == L(name) then v = name; break end
                end
                local vis = EDM.db.profile.visibility
                -- Reset all combat toggles
                vis.autoShow = false; vis.autoHide = false
                vis.hideInCombat = false; vis.fadeOutOfCombat = false
                vis.combatAlpha = false
                -- Set the selected mode
                if v == "Show Only in Combat" then
                    vis.autoShow = true; vis.autoHide = true
                elseif v == "Auto-Show in Combat" then
                    vis.autoShow = true
                elseif v == "Auto-Hide OOC" then
                    vis.autoHide = true
                elseif v == "Hide in Combat" then
                    vis.hideInCombat = true
                elseif v == "Fade Out of Combat" then
                    vis.fadeOutOfCombat = true
                elseif v == "Combat Alpha" then
                    vis.combatAlpha = true
                end
                -- Apply immediately so the user sees the effect
                if EDM.Core and EDM.Core.UpdateVisibility then
                    EDM.Core:UpdateVisibility(EDM.Core.inCombat)
                end
                -- The opacity sliders below depend on the choice; they were
                -- only built when the tab was, so a new choice showed none.
                C_Timer.After(0, function()
                    local panel = Config.quickPanel
                    if panel and panel.selectedTab and panel:IsShown() then Config:SelectTab(panel.selectedTab) end
                end)
            end,
            BEHAVIORS)
        -- Conditional sliders based on selected mode
        local vis = EDM.db.profile.visibility
        if vis.fadeOutOfCombat then
            y = y + self:CreateSliderRow(y, "Fade Opacity",
                function() return EDM.db.profile.visibility.fadeOpacity or 0.5 end,
                function(v) EDM.db.profile.visibility.fadeOpacity = v end, 0.1, 0.9, 0.05, "")
        end
        if vis.combatAlpha then
            y = y + self:CreateSliderRow(y, "In-Combat Alpha",
                function() return EDM.db.profile.visibility.inCombatAlpha or 1.0 end,
                function(v) EDM.db.profile.visibility.inCombatAlpha = v end, 0.0, 1.0, 0.05, "")
            y = y + self:CreateSliderRow(y, "Out-of-Combat Alpha",
                function() return EDM.db.profile.visibility.outOfCombatAlpha or 0.7 end,
                function(v) EDM.db.profile.visibility.outOfCombatAlpha = v end, 0.0, 1.0, 0.05, "")
        end
        y = y + self:CreateDualToggleRow(y, "Only in Group",
            function() return EDM.db.profile.visibility.showOnlyInGroup end,
            function(v) EDM.db.profile.visibility.showOnlyInGroup = v end,
            "Only in Instances",
            function() return EDM.db.profile.visibility.showOnlyInInstance end,
            function(v) EDM.db.profile.visibility.showOnlyInInstance = v end)
        y = y + self:CreateToggleRow(y, "Hide in PvP", nil,
            function() return EDM.db.profile.visibility.hideInPvP end,
            function(v) EDM.db.profile.visibility.hideInPvP = v end)
    end

    -- ── Tooltip ──
    h, open = self:CreateSection(y, "tooltip", L("Tooltip"), true)
    y = y + h
    if open then
        y = y + self:CreateDropdownRow(y, "Font",
            function() return EDM.db.profile.tooltip.font or C.DEFAULT_FONT_NAME end,
            function(v) EDM.db.profile.tooltip.font = v; LivePreview() end,
            GetFontOptions())
        y = y + self:CreateSliderRow(y, "Max Spells",
            function() return EDM.db.profile.tooltip.maxSpells or 30 end,
            function(v) EDM.db.profile.tooltip.maxSpells = v; LivePreview() end, 3, 30, 1, "")
        y = y + self:CreateSliderRow(y, "Text Size",
            function() return EDM.db.profile.tooltip.fontSize or 10 end,
            function(v) EDM.db.profile.tooltip.fontSize = v; LivePreview() end, 8, 16, 1, "pt")
        y = y + self:CreateSliderRow(y, "Header Size",
            function() return EDM.db.profile.tooltip.headerFontSize or 12 end,
            function(v) EDM.db.profile.tooltip.headerFontSize = v; LivePreview() end, 9, 18, 1, "pt")
        y = y + self:CreateColorRow(y, "Header Color",
            function() return EDM.db.profile.tooltip.headerColor or {r=1,g=0.82,b=0,a=1} end,
            function(v) EDM.db.profile.tooltip.headerColor = v; LivePreview() end)
        y = y + self:CreateColorRow(y, "Text Color",
            function() return EDM.db.profile.tooltip.textColor or {r=0.90,g=0.90,b=0.90,a=1} end,
            function(v) EDM.db.profile.tooltip.textColor = v; LivePreview() end)
        y = y + self:CreateColorRow(y, "Value Color",
            function() return EDM.db.profile.tooltip.valueColor or {r=0.70,g=0.80,b=1.0,a=1} end,
            function(v) EDM.db.profile.tooltip.valueColor = v; LivePreview() end)
        y = y + self:CreateColorRow(y, "Background",
            function() return EDM.db.profile.tooltip.backgroundColor or {r=0.05,g=0.05,b=0.08,a=0.95} end,
            function(v) EDM.db.profile.tooltip.backgroundColor = v; LivePreview() end)
        y = y + self:CreateColorRow(y, "Border",
            function() return EDM.db.profile.tooltip.borderColor or {r=0.25,g=0.25,b=0.35,a=0.9} end,
            function(v) EDM.db.profile.tooltip.borderColor = v; LivePreview() end)
        y = y + self:CreateDualToggleRow(y, "Spell Icons",
            function() return EDM.db.profile.tooltip.showSpellIcons ~= false end,
            function(v) EDM.db.profile.tooltip.showSpellIcons = v end,
            nil, nil, nil)
    end

    -- ── Graph ──
    h, open = self:CreateSection(y, "graph", L("Graph"), true)
    y = y + h
    if open then
        y = y + self:CreateToggleRow(y, "Enable Graph", "Toggle DPS/HPS graph",
            function() return EDM.db.profile.graph.enabled end,
            function(v)
                EDM.db.profile.graph.enabled = v
                if EDM.Graph then
                    if v then
                        if not EDM.Graph.frame then
                            local parent = UIParent
                            if EDM.UI and EDM.UI.instances then
                                for _, inst in pairs(EDM.UI.instances) do
                                    if inst and inst.frame then parent = inst.frame; break end
                                end
                            end
                            EDM.Graph:Initialize(parent)
                        end
                        EDM.Graph:Show()
                    else EDM.Graph:Hide() end
                end
            end)
        y = y + self:CreateSliderRow(y, "Graph Width",
            function() return EDM.db.profile.graph.width end,
            function(v) EDM.db.profile.graph.width = v; if EDM.Graph and EDM.Graph.frame then EDM.Graph.frame:SetWidth(v) end end, 200, 800, 10, "px")
        y = y + self:CreateSliderRow(y, "Graph Height",
            function() return EDM.db.profile.graph.height end,
            function(v) EDM.db.profile.graph.height = v; if EDM.Graph and EDM.Graph.frame then EDM.Graph.frame:SetHeight(v) end end, 100, 400, 10, "px")
        y = y + self:CreateSliderRow(y, "Line Width",
            function() return EDM.db.profile.graph.lineWidth end,
            function(v) EDM.db.profile.graph.lineWidth = v end, 1, 5, 0.5, "px")
    end

    -- ── PvP & Death Recap ──
    h, open = self:CreateSection(y, "pvp", L("PvP & Death Recap"), true)
    y = y + h
    if open then
        y = y + self:CreateToggleRow(y, "Death Recap", "Styled overlay when Blizzard's Death Recap opens",
            function() return EDM.db.profile.deathRecap and EDM.db.profile.deathRecap.enabled end,
            function(v)
                EDM.db.profile.deathRecap = EDM.db.profile.deathRecap or {}
                EDM.db.profile.deathRecap.enabled = v
                if v and EDM.UI.DeathRecap and EDM.UI.DeathRecap.Initialize then
                    pcall(EDM.UI.DeathRecap.Initialize, EDM.UI.DeathRecap)
                end
            end)
        y = y + self:CreateToggleRow(y, "Arena Summary", "Scoreboard window when an arena match completes",
            function() return EDM.db.profile.arenaSummary and EDM.db.profile.arenaSummary.enabled end,
            function(v)
                EDM.db.profile.arenaSummary = EDM.db.profile.arenaSummary or {}
                EDM.db.profile.arenaSummary.enabled = v
                if v and EDM.UI.ArenaSummary and EDM.UI.ArenaSummary.Initialize then
                    pcall(EDM.UI.ArenaSummary.Initialize, EDM.UI.ArenaSummary)
                end
            end)
    end

    -- ── Advanced ──
    h, open = self:CreateSection(y, "advanced", L("Advanced"), true)
    y = y + h
    if open then
        y = y + self:CreateDualToggleRow(y, "Debug Mode",
            function() return EDM.db.profile.advanced and EDM.db.profile.advanced.debugMode end,
            function(v) EDM.db.profile.advanced = EDM.db.profile.advanced or {}; EDM.db.profile.advanced.debugMode = v end,
            "Record Timeline",
            function() return EDM.db.profile.advanced and EDM.db.profile.advanced.recordTimeline end,
            function(v) EDM.db.profile.advanced = EDM.db.profile.advanced or {}; EDM.db.profile.advanced.recordTimeline = v end)
    end

    self.quickPanel.scrollChild:SetHeight(y + 20)
end

--- Tab: Mythic Dungeon ---
-- "Mythic Dungeon" panel: DPS calculation mode, segment handling for boss
-- pulls + trash, and the end-of-run summary panel.

function Config:BuildMythicDungeonTab()
    local panel = self.quickPanel
    local y = 0
    local h, open

    local function ensureM()
        EDM.db.profile.mythicDungeon = EDM.db.profile.mythicDungeon or {
            dpsMode      = "combat",   -- "combat" or "dungeon"
            newSegmentOnBossPull = true,
            mergeTrash           = true,
            showEndPanel         = true,
            autoCloseSeconds     = 90,
        }
        return EDM.db.profile.mythicDungeon
    end

    -- ── DPS calculation ──
    h, open = self:CreateSection(y, "mdun_dps", L("DPS calculation for the whole segment"), true)
    y = y + h
    if open then
        y = y + self:CreateDropdownRow(y, "DPS denominator",
            function() return ensureM().dpsMode or "combat" end,
            function(v) ensureM().dpsMode = v end,
            {
                ["combat"]  = L("Time in combat"),
                ["dungeon"] = L("Dungeon run time"),
            })
    end

    -- ── Segments ──
    h, open = self:CreateSection(y, "mdun_seg", L("Segments"), true)
    y = y + h
    if open then
        y = y + self:CreateToggleRow(y, "New segment on boss pull",
            "Start a fresh segment whenever a Mythic+ boss is engaged.",
            function() return ensureM().newSegmentOnBossPull ~= false end,
            function(v) ensureM().newSegmentOnBossPull = v end)

        y = y + self:CreateToggleRow(y, "Merge trash",
            "Roll consecutive trash combats into a single trash segment.",
            function() return ensureM().mergeTrash ~= false end,
            function(v) ensureM().mergeTrash = v end)
    end

    -- ── End-of-run panel ──
    h, open = self:CreateSection(y, "mdun_panel", L("Panels"), true)
    y = y + h
    if open then
        y = y + self:CreateToggleRow(y, "Show end-of-M+ panel",
            "Display a summary panel when the Mythic+ run completes.",
            function() return ensureM().showEndPanel ~= false end,
            function(v) ensureM().showEndPanel = v end)

        y = y + self:CreateSliderRow(y, "Auto-close (seconds)",
            function() return ensureM().autoCloseSeconds or 90 end,
            function(v) ensureM().autoCloseSeconds = v end,
            10, 600, 5, " s")
    end

    -- ── Status / hint card ──
    do
        local card = CreateFrame("Frame", nil, panel.scrollChild, "BackdropTemplate")
        card:SetHeight(64)
        card:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -y - 6)
        card:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -14, -y - 6)
        card.bg = card:CreateTexture(nil, "BACKGROUND")
        card.bg:SetAllPoints()
        card.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
        card.bg:SetVertexColor(BG_CARD[1], BG_CARD[2], BG_CARD[3], 0.55)
        card.text = card:CreateFontString(nil, "OVERLAY")
        SF(card.text, FONT, 11, "")
        card.text:SetPoint("TOPLEFT", 14, -10)
        card.text:SetPoint("BOTTOMRIGHT", -14, 10)
        card.text:SetJustifyH("LEFT")
        card.text:SetJustifyV("TOP")
        card.text:SetTextColor(unpack(TEXT_SECONDARY))
        card.text:SetText(L("MDUN_INFO_TEXT"))
        y = y + 70
    end

    panel.scrollChild:SetHeight(y + 20)
end

--- Tab: Broadcaster Tools ---
-- "Broadcaster Tools" panel: Action Tracker / Event Tracker / Arena DPS Bar
-- enable flags + general broadcast options.

function Config:BuildBroadcasterToolsTab()
    local panel = self.quickPanel
    local y = 0
    local h, open

    local function ensureB()
        EDM.db.profile.broadcaster = EDM.db.profile.broadcaster or {
            actionTracker      = false,
            eventTracker       = false,
            arenaDpsBar        = false,
            suppressAlerts     = false,
            sixtyUpdatesPerSec = false,
            disableMythicStuff = false,
            disableMythicChart = true,
            clearCacheRegularly= true,
            hideYellowHelptips = false,
        }
        return EDM.db.profile.broadcaster
    end

    local BT = EDM.BroadcasterTools

    -- ── Helper: create Enable/Disable + Options button pair ──
    local function CreateToolButtons(parentFrame, yOff, isEnabled, onToggle, settingKey)
        local row = CreateFrame("Frame", nil, parentFrame)
        row:SetHeight(28)
        row:SetPoint("TOPLEFT", parentFrame, "TOPLEFT", 14, -yOff)
        row:SetPoint("TOPRIGHT", parentFrame, "TOPRIGHT", -14, -yOff)

        local function MakeBtn(text, r, g, b, anchor, relAnchor, xOff)
            local btn = CreateFrame("Button", nil, row, "BackdropTemplate")
            btn:SetSize(120, 24)
            btn:SetPoint(anchor, row, relAnchor, xOff, 0)
            btn:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8X8",
                edgeFile = "Interface\\Buttons\\WHITE8X8",
                edgeSize = 1,
                insets = {left = 1, right = 1, top = 1, bottom = 1}
            })
            btn:SetBackdropColor(r, g, b, 0.55)
            btn:SetBackdropBorderColor(r + 0.12, g + 0.12, b + 0.12, 0.45)
            local label = btn:CreateFontString(nil, "OVERLAY")
            SF(label, FONT, 10, "")
            label:SetPoint("CENTER")
            label:SetText(text)
            label:SetTextColor(0.95, 0.95, 1, 1)
            btn.label = label
            btn:SetScript("OnEnter", function(self) self:SetBackdropColor(r + 0.10, g + 0.10, b + 0.10, 0.75) end)
            btn:SetScript("OnLeave", function(self) self:SetBackdropColor(r, g, b, 0.55) end)
            return btn
        end

        -- Toggle button (Enable / Disable)
        local toggleBtn = MakeBtn(
            isEnabled and L("Disable") or L("Enable"),
            isEnabled and 0.60 or 0.20,
            isEnabled and 0.22 or 0.55,
            isEnabled and 0.22 or 0.25,
            "LEFT", "LEFT", 0)

        toggleBtn:SetScript("OnClick", function()
            local newVal = not isEnabled
            onToggle(newVal)
            Config:SelectTab(panel.selectedTab)
        end)

        -- Options button → opens the corresponding options panel
        local optBtn = MakeBtn(L("Options"), 0.35, 0.35, 0.40, "LEFT", "LEFT", 128)
        optBtn:SetScript("OnClick", function()
            if not BT then return end
            if settingKey == "actionTracker" then
                BT:OpenActionTrackerOptions()
            elseif settingKey == "eventTracker" then
                BT:OpenEventTrackerOptions()
            elseif settingKey == "arenaDpsBar" then
                BT:OpenArenaDpsBarOptions()
            end
        end)

        return 32
    end

    -- ── Helper: tracker preview card with description ──
    local function CreateTrackerCard(yOff, title, desc, isEnabled, settingKey, btModule, needsCombatLog)
        h, open = self:CreateSection(yOff, "btool_" .. settingKey, L(title), true)
        local totalH = h
        -- Trackers that read the combat log cannot work at all on 12.0+, so show
        -- why instead of offering a switch that would do nothing.
        local unavailable = needsCombatLog and not EDM.hasCombatLog
        if open then
            -- Description text
            local descFrame = CreateFrame("Frame", nil, panel.scrollChild)
            descFrame:SetHeight(36)
            descFrame:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -(yOff + totalH))
            descFrame:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -14, -(yOff + totalH))
            local descText = descFrame:CreateFontString(nil, "OVERLAY")
            SF(descText, FONT, 10, "")
            descText:SetPoint("TOPLEFT", 0, 0)
            descText:SetPoint("TOPRIGHT", -0, 0)
            descText:SetJustifyH("LEFT")
            descText:SetTextColor(TEXT_SECONDARY[1], TEXT_SECONDARY[2], TEXT_SECONDARY[3], 0.90)
            descText:SetText(L(desc))
            totalH = totalH + 38

            if unavailable then
                local warnFrame = CreateFrame("Frame", nil, panel.scrollChild)
                warnFrame:SetHeight(30)
                warnFrame:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -(yOff + totalH))
                warnFrame:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -14, -(yOff + totalH))
                local warnText = warnFrame:CreateFontString(nil, "OVERLAY")
                SF(warnText, FONT, 10, "")
                warnText:SetPoint("TOPLEFT", 0, 0)
                warnText:SetPoint("TOPRIGHT", 0, 0)
                warnText:SetJustifyH("LEFT")
                warnText:SetTextColor(1.00, 0.55, 0.25, 1)
                warnText:SetText(L("REQUIRES_COMBAT_LOG"))
                totalH = totalH + 32
            else
                -- Enable/Disable + Options buttons
                totalH = totalH + CreateToolButtons(panel.scrollChild, yOff + totalH, isEnabled,
                    function(newVal)
                        ensureB()[settingKey] = newVal
                        if BT and btModule then
                            if newVal then
                                btModule:Enable()
                            else
                                btModule:Disable()
                            end
                        end
                    end, settingKey)
            end
        end
        return totalH
    end

    -- ── Action Tracker ──
    local atEnabled = ensureB().actionTracker == true
    y = y + CreateTrackerCard(y, "Action Tracker",
        "Show the spells you are casting, allowing you to follow your decision making and learn your rotation.",
        atEnabled, "actionTracker", BT and BT.ActionTracker)

    -- ── Event Tracker ──
    local etEnabled = ensureB().eventTracker == true
    y = y + CreateTrackerCard(y, "Event Tracker",
        "Show what's happening near you so the viewer can follow what's going on. Show cooldowns, CC, spell interruption. Useful on any group content.",
        etEnabled, "eventTracker", BT and BT.EventTracker, true)

    -- ── Arena DPS Bar ──
    local abEnabled = ensureB().arenaDpsBar == true
    y = y + CreateTrackerCard(y, "Arena DPS Bar",
        "Show a bar which grows to the side of the team doing most damage in the last 5 seconds.",
        abEnabled, "arenaDpsBar", BT and BT.ArenaDpsBar, true)

    -- ── General broadcast options ──
    h, open = self:CreateSection(y, "btool_general", L("General"), true)
    y = y + h
    if open then
        y = y + self:CreateToggleRow(y, "Suppress Alerts",
            "When ON, the addon's own chat-frame messages (Print) are silenced. Useful for stream overlays.",
            function() return ensureB().suppressAlerts == true end,
            function(v) ensureB().suppressAlerts = v end)

        y = y + self:CreateToggleRow(y, "60 Updates per Second",
            "Run the bar refresh at ~60Hz instead of the configured rate. Smoother bars; more CPU.",
            function() return ensureB().sixtyUpdatesPerSec == true end,
            function(v)
                ensureB().sixtyUpdatesPerSec = v
                if EDM.Core and EDM.Core.StartUpdateTimer then
                    pcall(EDM.Core.StartUpdateTimer, EDM.Core)
                end
            end)

        -- ("Disable Mythic+ Stuff", "Disable Mythic+ Chart", "Clear Cache
        -- Regularly" and "Hide Yellow Helptips" used to follow: saved, never
        -- read. The Mythic+ tab and chart they referred to do not exist.)
    end

    -- ── Info card ──
    do
        local card = CreateFrame("Frame", nil, panel.scrollChild, "BackdropTemplate")
        card:SetHeight(64)
        card:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -y - 6)
        card:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -14, -y - 6)
        card.bg = card:CreateTexture(nil, "BACKGROUND")
        card.bg:SetAllPoints()
        card.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
        card.bg:SetVertexColor(BG_CARD[1], BG_CARD[2], BG_CARD[3], 0.55)
        card.text = card:CreateFontString(nil, "OVERLAY")
        SF(card.text, FONT, 11, "")
        card.text:SetPoint("TOPLEFT", 14, -10)
        card.text:SetPoint("BOTTOMRIGHT", -14, 10)
        card.text:SetJustifyH("LEFT")
        card.text:SetJustifyV("TOP")
        card.text:SetTextColor(unpack(TEXT_SECONDARY))
        card.text:SetText(L("BROADCAST_INFO_TEXT"))
        y = y + 70
    end

    panel.scrollChild:SetHeight(y + 20)
end

--- Tab: Tools ---
-- The small windows beside the meter. One card per tool: what it does, a button
-- that opens it, and its switches. The tools register themselves (Modules/Tools).

function Config:BuildToolsTab()
    local panel = self.quickPanel
    local y = 0
    local h, open
    local Tools = EDM.Tools
    if not Tools then
        panel.scrollChild:SetHeight(40)
        return
    end

    for _, def in ipairs(Tools.list) do
        if Tools:IsAvailable(def) then
            h, open = self:CreateSection(y, "tool_" .. def.id,
                (def.icon and (Tools.Inline(def.icon, 14) .. " ") or "") .. L(def.name), true)
            y = y + h
            if open then
                y = y + self:CreateNoteRow(y, def.desc)

                local row = CreateFrame("Frame", nil, panel.scrollChild)
                row:SetHeight(32)
                row:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -y)
                row:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -14, -y)
                local btn = Tools.NewButton(row, L("Open"), 120)
                btn:SetPoint("LEFT", 18, 0)
                btn:SetScript("OnClick", function() Tools:Open(def.id) end)
                y = y + 38

                for _, opt in ipairs(def.options or {}) do
                    y = y + self:CreateToggleRow(y, opt.label, opt.tip, opt.get, opt.set)
                end
            end
        end
    end

    panel.scrollChild:SetHeight(y + 20)
end

--- Tab: Debug ---
-- Embedded debug console + diagnostic panel, matching the addon's settings design.

function Config:BuildDebugTab()
    local panel = self.quickPanel
    local y = 0
    local h, open
    local DC = EDM.DebugConsole

    local function ensureAdv()
        EDM.db.profile.advanced = EDM.db.profile.advanced or {}
        return EDM.db.profile.advanced
    end

    -- Pill button helper matching addon style
    local function MakePillBtn(parent, label, xOff, yOff, w, onClick, cr, cg, cb)
        cr, cg, cb = cr or ACCENT.r, cg or ACCENT.g, cb or ACCENT.b
        local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
        btn:SetSize(w or 100, 24)
        btn:SetPoint("TOPLEFT", xOff, yOff)
        btn:SetBackdrop({
            bgFile   = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        btn:SetBackdropColor(cr * 0.50, cg * 0.50, cb * 0.50, 0.70)
        btn:SetBackdropBorderColor(cr, cg, cb, 0.35)
        local fill = btn:CreateTexture(nil, "BACKGROUND", nil, 1)
        fill:SetAllPoints()
        fill:SetColorTexture(cr * 0.50, cg * 0.50, cb * 0.50, 0.70)
        btn.fill = fill
        local lbl = btn:CreateFontString(nil, "OVERLAY")
        SF(lbl, FONT, 9, "OUTLINE")
        lbl:SetPoint("CENTER")
        lbl:SetText(label)
        lbl:SetTextColor(0.98, 0.98, 0.98, 1)
        btn:SetScript("OnClick", onClick)
        btn:SetScript("OnEnter", function(s)
            s:SetBackdropBorderColor(cr * 1.2, cg * 1.2, cb * 1.2, 0.55)
            s.fill:SetVertexColor(cr * 0.70, cg * 0.70, cb * 0.70, 0.85)
        end)
        btn:SetScript("OnLeave", function(s)
            s:SetBackdropBorderColor(cr, cg, cb, 0.35)
            s.fill:SetVertexColor(cr * 0.50, cg * 0.50, cb * 0.50, 0.70)
        end)
        return btn
    end

    -- ── General ──
    h, open = self:CreateSection(y, "dbg_general", L("General"), true)
    y = y + h
    if open then
        y = y + self:CreateDualToggleRow(y, L("Debug Mode"),
            function() return ensureAdv().debugMode end,
            function(v) ensureAdv().debugMode = v end,
            L("Record Timeline"),
            function() return ensureAdv().recordTimeline end,
            function(v) ensureAdv().recordTimeline = v end)
    end

    -- ── Embedded Console ──
    h, open = self:CreateSection(y, "dbg_console", L("Console"), true)
    y = y + h
    if open then
        local CONSOLE_H = 260
        local contentW = PANEL_WIDTH - SIDEBAR_WIDTH - 30

        -- Console container card
        local card = CreateFrame("Frame", nil, panel.scrollChild, "BackdropTemplate")
        card:SetHeight(CONSOLE_H)
        card:SetPoint("TOPLEFT", 10, -y)
        card:SetPoint("TOPRIGHT", -10, -y)
        card:SetBackdrop({
            bgFile   = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        card:SetBackdropColor(BG_CARD[1] * 0.7, BG_CARD[2] * 0.7, BG_CARD[3] * 0.7, BG_CARD[4])
        card:SetBackdropBorderColor(unpack(BG_CARD_BORDER))

        -- Toolbar row inside card
        local toolH = 26
        local toolBar = CreateFrame("Frame", nil, card)
        toolBar:SetHeight(toolH)
        toolBar:SetPoint("TOPLEFT", 1, -1)
        toolBar:SetPoint("TOPRIGHT", -1, -1)
        local toolBg = toolBar:CreateTexture(nil, "BACKGROUND")
        toolBg:SetAllPoints()
        toolBg:SetColorTexture(BG_CARD[1] * 0.85, BG_CARD[2] * 0.85, BG_CARD[3] * 0.85, 1)

        -- Toolbar buttons
        local bx = 4
        local function ToolBtn(label, onClick, r, g, b)
            local btn = MakePillBtn(toolBar, label, bx, -2, #label * 7 + 16, onClick, r, g, b)
            btn:SetHeight(22)
            bx = bx + btn:GetWidth() + 3
            return btn
        end

        ToolBtn("Clear", function()
            if DC then DC:Clear() end
            self:_RefreshConsoleOutput()
        end, 0.70, 0.30, 0.30)
        ToolBtn("Diag", function()
            if DC then DC:ProcessCommand("diag") end
            self:_RefreshConsoleOutput()
        end, 0.25, 0.65, 0.35)
        ToolBtn("Errors", function()
            if DC then DC:ProcessCommand("errors") end
            self:_RefreshConsoleOutput()
        end, 0.75, 0.25, 0.25)
        ToolBtn("Mem", function()
            if DC then DC:ProcessCommand("mem") end
            self:_RefreshConsoleOutput()
        end, 0.30, 0.55, 0.80)
        ToolBtn("Info", function()
            if DC then DC:ProcessCommand("info") end
            self:_RefreshConsoleOutput()
        end, 0.50, 0.50, 0.65)

        -- Divider below toolbar
        local toolDiv = card:CreateTexture(nil, "ARTWORK")
        toolDiv:SetHeight(1)
        toolDiv:SetPoint("TOPLEFT", 1, -(toolH + 1))
        toolDiv:SetPoint("TOPRIGHT", -1, -(toolH + 1))
        toolDiv:SetColorTexture(BG_CARD_BORDER[1], BG_CARD_BORDER[2], BG_CARD_BORDER[3], BG_CARD_BORDER[4])

        -- Output scroll area
        local scrollF = CreateFrame("ScrollFrame", "EDM_DBGConsoleScroll", card, "UIPanelScrollFrameTemplate")
        scrollF:SetPoint("TOPLEFT", 4, -(toolH + 4))
        scrollF:SetPoint("BOTTOMRIGHT", -24, 30)

        local scrollChild = CreateFrame("Frame", nil, scrollF)
        scrollChild:SetSize(contentW - 50, 1)
        scrollF:SetScrollChild(scrollChild)

        local output = CreateFrame("EditBox", nil, scrollChild)
        output:SetMultiLine(true)
        output:SetAutoFocus(false)
        output:SetFontObject(GameFontHighlightSmall)
        SF(output, FONT, 10, "")
        output:SetWidth(contentW - 50)
        output:SetPoint("TOPLEFT", 2, 0)
        output:SetTextColor(unpack(TEXT_SECONDARY))
        output:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
        output:EnableMouse(true)
        output:SetMaxLetters(99999)

        panel._dbgOutput  = output
        panel._dbgScrollF = scrollF

        -- Register live-refresh callback so new DC:AddLine() calls update us
        -- Throttled to at most once per 0.05s to avoid frame drops during bursts
        if DC then
            local pendingRefresh = false
            DC._onLineAdded = function()
                if pendingRefresh then return end
                pendingRefresh = true
                C_Timer.After(0.05, function()
                    pendingRefresh = false
                    Config:_RefreshConsoleOutput()
                end)
            end
        end

        -- Populate from DC's allLines
        self:_RefreshConsoleOutput()

        -- Input line at bottom of card
        local inputBg = card:CreateTexture(nil, "ARTWORK")
        inputBg:SetHeight(1)
        inputBg:SetPoint("BOTTOMLEFT", 1, 27)
        inputBg:SetPoint("BOTTOMRIGHT", -1, 27)
        inputBg:SetColorTexture(BG_CARD_BORDER[1], BG_CARD_BORDER[2], BG_CARD_BORDER[3], BG_CARD_BORDER[4])

        local inputBox = CreateFrame("EditBox", nil, card, "BackdropTemplate")
        inputBox:SetHeight(24)
        inputBox:SetPoint("BOTTOMLEFT", 4, 3)
        inputBox:SetPoint("BOTTOMRIGHT", -4, 3)
        inputBox:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8"})
        inputBox:SetBackdropColor(BG_CARD[1] * 0.60, BG_CARD[2] * 0.60, BG_CARD[3] * 0.60, 1)
        inputBox:SetAutoFocus(false)
        inputBox:SetFontObject(ChatFontNormal)
        SF(inputBox, FONT, 10, "")
        inputBox:SetTextColor(ACCENT.r, ACCENT.g, ACCENT.b, 1)
        inputBox:SetTextInsets(18, 6, 0, 0)
        inputBox:SetMaxLetters(300)

        local prompt = inputBox:CreateFontString(nil, "OVERLAY")
        SF(prompt, FONT, 10, "")
        prompt:SetPoint("LEFT", 4, 0)
        prompt:SetTextColor(ACCENT.r * 0.7, ACCENT.g * 0.7, ACCENT.b * 0.7, 1)
        prompt:SetText("> ")

        -- Tab completion
        local completions = {
            "help", "clear", "diag", "errors", "log", "debug", "info",
            "events", "mem", "gc", "reset", "reload", "search", "profile",
            "segments", "fps", "api", "lua",
        }
        inputBox:SetScript("OnTabPressed", function(self)
            local text = self:GetText():lower()
            if text == "" then return end
            for _, c in ipairs(completions) do
                if c:sub(1, #text) == text and c ~= text then
                    self:SetText(c)
                    self:SetCursorPosition(#c)
                    return
                end
            end
        end)

        inputBox:SetScript("OnEnterPressed", function(self)
            local cmd = self:GetText()
            self:SetText("")
            if cmd and cmd ~= "" then
                if DC then
                    DC:ProcessCommand(cmd)
                    Config:_RefreshConsoleOutput()
                end
            end
        end)
        inputBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

        -- Command history via shared DC.cmdHistory
        inputBox:SetScript("OnKeyDown", function(self, key)
            if not DC then return end
            local hist = DC.cmdHistory or {}
            if key == "UP" then
                if #hist > 0 then
                    DC.cmdHistoryIdx = math.min((DC.cmdHistoryIdx or 0) + 1, #hist)
                    self:SetText(hist[#hist - DC.cmdHistoryIdx + 1] or "")
                end
            elseif key == "DOWN" then
                DC.cmdHistoryIdx = math.max((DC.cmdHistoryIdx or 0) - 1, 0)
                if DC.cmdHistoryIdx > 0 then
                    self:SetText(hist[#hist - DC.cmdHistoryIdx + 1] or "")
                else
                    self:SetText("")
                end
            end
        end)

        y = y + CONSOLE_H + 6
    end

    -- ── System Diagnostic ──
    h, open = self:CreateSection(y, "dbg_diag", L("System Diagnostic"), true)
    y = y + h
    if open then
        local results = (EDM.Utils and EDM.Utils.RunDiagnostic) and EDM.Utils.RunDiagnostic() or {}
        local passes, fails = 0, 0
        for _, r in ipairs(results) do
            if r.ok then passes = passes + 1 else fails = fails + 1 end
        end

        local sumRow = CreateFrame("Frame", nil, panel.scrollChild)
        sumRow:SetHeight(24)
        sumRow:SetPoint("TOPLEFT", 0, -y)
        sumRow:SetPoint("TOPRIGHT", 0, -y)
        local sumText = sumRow:CreateFontString(nil, "OVERLAY")
        SF(sumText, FONT, 10, "OUTLINE")
        sumText:SetPoint("LEFT", 14, 0)
        if fails == 0 then
            sumText:SetTextColor(0.20, 0.85, 0.35, 1)
            sumText:SetText(string.format("|cff00ff00OK|r  All %d checks passed", passes))
        else
            sumText:SetTextColor(1.0, 0.40, 0.35, 1)
            sumText:SetText(string.format("|cffff0000X|r  %d passed, %d FAILED", passes, fails))
        end
        y = y + 26

        for _, r in ipairs(results) do
            local row = CreateFrame("Frame", nil, panel.scrollChild)
            row:SetHeight(18)
            row:SetPoint("TOPLEFT", 0, -y)
            row:SetPoint("TOPRIGHT", 0, -y)

            local icon = row:CreateFontString(nil, "OVERLAY")
            SF(icon, FONT, 9, "")
            icon:SetPoint("LEFT", 18, 0)
            icon:SetText(r.ok and "|cff00cc00PASS|r" or "|cffff3333FAIL|r")

            local name = row:CreateFontString(nil, "OVERLAY")
            SF(name, FONT, 9, "")
            name:SetPoint("LEFT", 60, 0)
            name:SetTextColor(unpack(TEXT_PRIMARY))
            name:SetText(r.name)

            local detail = row:CreateFontString(nil, "OVERLAY")
            SF(detail, FONT, 9, "")
            detail:SetPoint("LEFT", 200, 0)
            detail:SetPoint("RIGHT", row, "RIGHT", -14, 0)
            detail:SetJustifyH("LEFT")
            detail:SetTextColor(unpack(TEXT_SECONDARY))
            detail:SetText(r.detail or "")

            if not r.ok then
                local bg = row:CreateTexture(nil, "BACKGROUND")
                bg:SetAllPoints()
                bg:SetColorTexture(0.50, 0.10, 0.10, 0.15)
            end
            y = y + 18
        end

        -- Refresh button
        local refreshRow = CreateFrame("Frame", nil, panel.scrollChild)
        refreshRow:SetHeight(30)
        refreshRow:SetPoint("TOPLEFT", 0, -y)
        refreshRow:SetPoint("TOPRIGHT", 0, -y)
        MakePillBtn(refreshRow, L("Re-run"), 14, -3, 90, function()
            Config:SelectTab(Config:FindTabIndex("BuildDebugTab") or 1)
        end, 0.25, 0.55, 0.80)
        y = y + 32
    end

    -- ── Error Log ──
    h, open = self:CreateSection(y, "dbg_errors", L("Error Log"), true)
    y = y + h
    if open then
        local errLog = EDM.Utils and EDM.Utils._errorLog or {}
        if #errLog == 0 then
            local noErr = panel.scrollChild:CreateFontString(nil, "OVERLAY")
            SF(noErr, FONT, 10, "")
            noErr:SetPoint("TOPLEFT", 14, -y)
            noErr:SetTextColor(0.35, 0.75, 0.45, 1)
            noErr:SetText("|cff00cc00OK|r  No errors recorded.")
            y = y + 22
        else
            local countText = panel.scrollChild:CreateFontString(nil, "OVERLAY")
            SF(countText, FONT, 10, "")
            countText:SetPoint("TOPLEFT", 14, -y)
            countText:SetTextColor(1.0, 0.40, 0.35, 1)
            countText:SetText(string.format("|cffff3333X|r  %d error(s) recorded", #errLog))
            y = y + 22

            local showCount = math.min(#errLog, 15)
            for i = #errLog, math.max(#errLog - showCount + 1, 1), -1 do
                local e = errLog[i]
                local row = CreateFrame("Frame", nil, panel.scrollChild)
                row:SetHeight(20)
                row:SetPoint("TOPLEFT", 0, -y)
                row:SetPoint("TOPRIGHT", 0, -y)

                local rbg = row:CreateTexture(nil, "BACKGROUND")
                rbg:SetAllPoints()
                rbg:SetColorTexture(0.40, 0.08, 0.08, (i % 2 == 0) and 0.08 or 0.04)

                local ts = row:CreateFontString(nil, "OVERLAY")
                SF(ts, FONT, 9, "")
                ts:SetPoint("LEFT", 14, 0)
                ts:SetTextColor(unpack(TEXT_DIM))
                ts:SetText(e.time or "?")

                local sys = row:CreateFontString(nil, "OVERLAY")
                SF(sys, FONT, 9, "")
                sys:SetPoint("LEFT", 84, 0)
                sys:SetTextColor(1.0, 0.50, 0.30, 1)
                sys:SetText(e.system or "?")

                local msg = row:CreateFontString(nil, "OVERLAY")
                SF(msg, FONT, 9, "")
                msg:SetPoint("LEFT", 170, 0)
                msg:SetPoint("RIGHT", row, "RIGHT", -14, 0)
                msg:SetJustifyH("LEFT")
                msg:SetTextColor(1.0, 0.70, 0.70, 1)
                msg:SetText(e.msg or "?")

                y = y + 20
            end
        end
    end

    -- ── System Info ──
    h, open = self:CreateSection(y, "dbg_info", L("System Info"), false)
    y = y + h
    if open then
        local C = EDM.Constants
        local infoLines = {
            {"Addon",      "EpicDamageMeter v" .. (C and C.VERSION or "?")},
            {"TOC",        tostring(EDM.tocVersion or "?")},
            {"Client",     EDM.isRetail and "Retail (Midnight)" or
                           EDM.isTBC and "TBC Anniversary" or
                           EDM.isWrath and "Wrath Titan Forged" or
                           EDM.isMoP and "MoP Classic" or
                           EDM.isForever and "Forever (Classic+)" or
                           EDM.isVanilla and "Classic Era" or "Unknown"},
            {"Locale",     GetLocale and GetLocale() or "?"},
        }
        if GetAddOnMemoryUsage then
            UpdateAddOnMemoryUsage()
            local mem = GetAddOnMemoryUsage("EpicDamageMeter")
            if mem then infoLines[#infoLines + 1] = {"Memory", string.format("%.1f KB", mem)} end
        end
        local fps = GetFramerate and GetFramerate() or 0
        infoLines[#infoLines + 1] = {"FPS", string.format("%.0f", fps)}
        if GetNetStats then
            local _, _, lh, lw = GetNetStats()
            infoLines[#infoLines + 1] = {"Latency", string.format("%dms / %dms", lh or 0, lw or 0)}
        end
        if EDM.db and EDM.db.GetCurrentProfile then
            infoLines[#infoLines + 1] = {"Profile", EDM.db:GetCurrentProfile() or "?"}
        end

        for idx, info in ipairs(infoLines) do
            local row = CreateFrame("Frame", nil, panel.scrollChild)
            row:SetHeight(20)
            row:SetPoint("TOPLEFT", 0, -y)
            row:SetPoint("TOPRIGHT", 0, -y)
            if idx % 2 == 0 then
                local rbg = row:CreateTexture(nil, "BACKGROUND")
                rbg:SetAllPoints()
                rbg:SetColorTexture(1, 1, 1, 0.02)
            end
            local lbl = row:CreateFontString(nil, "OVERLAY")
            SF(lbl, FONT, 9, "")
            lbl:SetPoint("LEFT", 14, 0)
            lbl:SetWidth(80)
            lbl:SetJustifyH("LEFT")
            lbl:SetTextColor(unpack(TEXT_SECONDARY))
            lbl:SetText(info[1])
            local val = row:CreateFontString(nil, "OVERLAY")
            SF(val, FONT, 9, "")
            val:SetPoint("LEFT", 100, 0)
            val:SetJustifyH("LEFT")
            val:SetTextColor(unpack(TEXT_PRIMARY))
            val:SetText(info[2])
            y = y + 20
        end
    end

    panel.scrollChild:SetHeight(y + 20)
end

-- Helper: refresh the embedded console output from DC's line buffer
function Config:_RefreshConsoleOutput()
    local panel = self.quickPanel
    if not panel or not panel._dbgOutput then return end
    local DC = EDM.DebugConsole
    -- Read allLines from DC module (stored as upvalue in DebugConsole.lua)
    -- We access them through DC:GetLines() if available, else show hint
    local lines = DC and DC:GetAllLines()
    if lines and #lines > 0 then
        local parts = {}
        for _, entry in ipairs(lines) do
            parts[#parts + 1] = entry.formatted
        end
        panel._dbgOutput:SetText(table.concat(parts, "\n"))
    else
        panel._dbgOutput:SetText("|cff888888Type a command below or click a toolbar button.|r")
    end
    -- Auto-scroll
    C_Timer.After(0.02, function()
        if panel._dbgScrollF then
            local maxS = panel._dbgScrollF:GetVerticalScrollRange()
            panel._dbgScrollF:SetVerticalScroll(maxS)
        end
    end)
end

--- Tab: Snake Minigame ---

function Config:BuildSnakeTab()
    local panel = self.quickPanel
    local sc    = panel.scrollChild
    local y     = 0

    -- ═════════════════════════════════════════════════════════
    -- CONSTANTS
    -- ═════════════════════════════════════════════════════════
    local COLS, ROWS = 24, 15
    local CELL       = 25
    local GAME_W     = COLS * CELL
    local GAME_H     = ROWS * CELL
    local BASE_SPEED = 0.125
    local MIN_SPEED  = 0.042
    local SPEED_DEC  = 0.003

    local acR, acG, acB = ACCENT.r, ACCENT.g, ACCENT.b
    local acHex = string.format("%02x%02x%02x",
        math.min(math.floor(acR * 255), 255),
        math.min(math.floor(acG * 255), 255),
        math.min(math.floor(acB * 255), 255))

    -- WoW-style rank names + item-quality colours
    local RANKS = {
        { at = 0,   name = "Worm",    hex = "1eff00" }, -- green
        { at = 50,  name = "Snake",   hex = "0070dd" }, -- blue
        { at = 120, name = "Serpent", hex = "a335ee" }, -- purple
        { at = 220, name = "Viper",   hex = "ff8000" }, -- orange
        { at = 350, name = "Python",  hex = "ff4040" }, -- red
        { at = 500, name = "Wyrm",    hex = "e6cc80" }, -- artifact
    }
    local function GetRank(s)
        for i = #RANKS, 1, -1 do if s >= RANKS[i].at then return i, RANKS[i] end end
        return 1, RANKS[1]
    end

    -- ═════════════════════════════════════════════════════════
    -- SAVED DATA
    -- ═════════════════════════════════════════════════════════
    local function Prof()
        return EDM.db and EDM.db.profile
    end
    local function GetHS()
        local p = Prof(); return p and p._snakeHighScore or 0
    end
    local function SaveHS(val)
        local p = Prof()
        if p and val > (p._snakeHighScore or 0) then
            p._snakeHighScore = val; return true
        end
        return false
    end
    local function GetStats()
        local p = Prof()
        if not p then return { played = 0, food = 0, longest = 0 } end
        p._snakeStats = p._snakeStats or { played = 0, food = 0, longest = 0 }
        return p._snakeStats
    end

    -- ═════════════════════════════════════════════════════════
    -- FORWARD-DECLARED UI REFS
    -- ═════════════════════════════════════════════════════════
    local scoreTxt, rankTxt, speedBar, speedLabel, hsTxt, statsTxt

    -- ═════════════════════════════════════════════════════════
    -- GAME STATE
    -- ═════════════════════════════════════════════════════════
    local snake, dir, nextDir, food
    local alive, score, paused, started
    local speed, elapsed, hasFocus
    local displayScore, prevRankIdx

    local function InitState()
        local cx, cy = math.floor(COLS / 2), math.floor(ROWS / 2)
        snake       = { { cx, cy }, { cx - 1, cy }, { cx - 2, cy } }
        dir         = { 1, 0 }
        nextDir     = { 1, 0 }
        food        = nil
        alive       = true
        score       = 0
        paused      = false
        started     = false
        speed       = BASE_SPEED
        elapsed     = 0
        hasFocus    = false
        displayScore = 0
        prevRankIdx = 1
    end
    InitState()

    -- ═════════════════════════════════════════════════════════
    -- HEADER
    -- ═════════════════════════════════════════════════════════
    local hdr = CreateFrame("Frame", nil, sc)
    hdr:SetHeight(36)
    hdr:SetPoint("TOPLEFT", 10, -y)
    hdr:SetPoint("TOPRIGHT", -10, -y)

    local titleIcon = hdr:CreateTexture(nil, "ARTWORK")
    titleIcon:SetSize(20, 20)
    titleIcon:SetPoint("LEFT", 4, 0)
    titleIcon:SetTexture("Interface\\Icons\\Ability_Hunter_SnakeTrap")
    titleIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local titleTxt = hdr:CreateFontString(nil, "OVERLAY")
    SF(titleTxt, FONT, 16, "OUTLINE")
    titleTxt:SetPoint("LEFT", titleIcon, "RIGHT", 6, 0)
    titleTxt:SetTextColor(acR, acG, acB, 1)
    titleTxt:SetText("Snake")

    scoreTxt = hdr:CreateFontString(nil, "OVERLAY")
    SF(scoreTxt, FONT, 14, "OUTLINE")
    scoreTxt:SetPoint("LEFT", titleTxt, "RIGHT", 16, 0)
    scoreTxt:SetTextColor(1, 1, 1, 1)

    rankTxt = hdr:CreateFontString(nil, "OVERLAY")
    SF(rankTxt, FONT, 10, "OUTLINE")
    rankTxt:SetPoint("LEFT", scoreTxt, "RIGHT", 12, 0)

    -- Speed bar (right side)
    speedLabel = hdr:CreateFontString(nil, "OVERLAY")
    SF(speedLabel, FONT, 9, "")
    speedLabel:SetPoint("RIGHT", -4, 0)
    speedLabel:SetTextColor(unpack(TEXT_DIM))

    local speedBarBg = hdr:CreateTexture(nil, "ARTWORK")
    speedBarBg:SetSize(80, 6)
    speedBarBg:SetPoint("RIGHT", speedLabel, "LEFT", -6, 0)
    speedBarBg:SetColorTexture(0.15, 0.16, 0.20, 0.80)

    speedBar = hdr:CreateTexture(nil, "ARTWORK", nil, 1)
    speedBar:SetHeight(6)
    speedBar:SetPoint("LEFT", speedBarBg, "LEFT", 0, 0)
    speedBar:SetWidth(1)
    speedBar:SetColorTexture(acR, acG, acB, 0.85)

    y = y + 38

    -- ═════════════════════════════════════════════════════════
    -- GRID
    -- ═════════════════════════════════════════════════════════
    local grid = CreateFrame("Frame", nil, sc, "BackdropTemplate")
    grid:SetSize(GAME_W + 6, GAME_H + 6)
    grid:SetPoint("TOP", sc, "TOP", 0, -y)
    grid:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    grid:SetBackdropColor(0.045, 0.050, 0.070, 1)
    grid:SetBackdropBorderColor(acR * 0.25, acG * 0.25, acB * 0.25, 0.50)
    panel._snakeGrid = grid

    -- subtle outer glow border
    local glowBorder = CreateFrame("Frame", nil, grid, "BackdropTemplate")
    glowBorder:SetPoint("TOPLEFT", -1, 1)
    glowBorder:SetPoint("BOTTOMRIGHT", 1, -1)
    glowBorder:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    glowBorder:SetBackdropBorderColor(acR * 0.15, acG * 0.15, acB * 0.15, 0.30)

    -- cell textures
    local cells = {}
    for x = 1, COLS do
        cells[x] = {}
        for cy2 = 1, ROWS do
            local t = grid:CreateTexture(nil, "ARTWORK")
            t:SetSize(CELL - 1, CELL - 1)
            t:SetPoint("TOPLEFT", grid, "TOPLEFT",
                       (x - 1) * CELL + 3, -((cy2 - 1) * CELL + 3))
            cells[x][cy2] = t
        end
    end

    -- ═════════════════════════════════════════════════════════
    -- OVERLAY SYSTEM
    -- ═════════════════════════════════════════════════════════
    local ovBg = grid:CreateTexture(nil, "ARTWORK", nil, 6)
    ovBg:SetAllPoints()
    ovBg:SetColorTexture(0, 0, 0, 0.65)
    ovBg:Hide()

    local ovMain = grid:CreateFontString(nil, "OVERLAY")
    SF(ovMain, FONT, 22, "OUTLINE")
    ovMain:SetPoint("CENTER", 0, 20)
    ovMain:Hide()

    local ovSub = grid:CreateFontString(nil, "OVERLAY")
    SF(ovSub, FONT, 11, "")
    ovSub:SetPoint("CENTER", 0, -6)
    ovSub:SetTextColor(unpack(TEXT_DIM))
    ovSub:Hide()

    local ovDetail = grid:CreateFontString(nil, "OVERLAY")
    SF(ovDetail, FONT, 9, "")
    ovDetail:SetPoint("CENTER", 0, -24)
    ovDetail:SetTextColor(unpack(TEXT_DIM))
    ovDetail:Hide()

    local function ShowOverlay(main, sub, detail, dim)
        ovMain:SetText(main or ""); ovMain:Show()
        ovSub:SetText(sub or "");   ovSub:Show()
        if detail then ovDetail:SetText(detail); ovDetail:Show()
        else ovDetail:Hide() end
        if dim then ovBg:Show() else ovBg:Hide() end
    end
    local function HideOverlay()
        ovMain:Hide(); ovSub:Hide(); ovDetail:Hide(); ovBg:Hide()
    end

    ShowOverlay(
        "|cff" .. acHex .. "Click to Play|r",
        "Arrow / WASD to steer  |  Space = pause",
        "High Score: |cffe6cc80" .. GetHS() .. "|r pts",
        true)

    -- ═════════════════════════════════════════════════════════
    -- EFFECTS: Death flash
    -- ═════════════════════════════════════════════════════════
    local deathFlash = grid:CreateTexture(nil, "OVERLAY", nil, 7)
    deathFlash:SetAllPoints()
    deathFlash:SetColorTexture(0.85, 0.08, 0.08, 0)
    deathFlash:Hide()

    local deathFlashAG = deathFlash:CreateAnimationGroup()
    local dfFade = deathFlashAG:CreateAnimation("Alpha")
    dfFade:SetFromAlpha(0.50)
    dfFade:SetToAlpha(0)
    dfFade:SetDuration(0.55)
    dfFade:SetSmoothing("OUT")
    deathFlashAG:SetScript("OnFinished", function() deathFlash:Hide() end)

    local function PlayDeathFlash()
        deathFlashAG:Stop()
        deathFlash:SetAlpha(0.50)
        deathFlash:Show()
        deathFlashAG:Play()
    end

    -- ═════════════════════════════════════════════════════════
    -- EFFECTS: Screen shake
    -- ═════════════════════════════════════════════════════════
    local shakeAG = grid:CreateAnimationGroup()
    local shakeOffsets = { { 6, 2 }, { -9, -3 }, { 5, 1 }, { -2, -1 } }
    for i, ofs in ipairs(shakeOffsets) do
        local s = shakeAG:CreateAnimation("Translation")
        s:SetOffset(ofs[1], ofs[2])
        s:SetDuration(0.035)
        s:SetOrder(i)
        s:SetSmoothing("NONE")
    end

    -- ═════════════════════════════════════════════════════════
    -- EFFECTS: Score popups (+10 floaters)
    -- ═════════════════════════════════════════════════════════
    local popups = {}
    local popupIdx = 0
    for i = 1, 6 do
        local fs = grid:CreateFontString(nil, "OVERLAY")
        SF(fs, FONT, 14, "OUTLINE")
        fs:SetTextColor(1, 0.85, 0.20, 1)
        fs:Hide()

        local ag = fs:CreateAnimationGroup()
        local move = ag:CreateAnimation("Translation")
        move:SetOffset(0, 30)
        move:SetDuration(0.60)
        move:SetSmoothing("OUT")
        local fade = ag:CreateAnimation("Alpha")
        fade:SetFromAlpha(1)
        fade:SetToAlpha(0)
        fade:SetDuration(0.50)
        fade:SetStartDelay(0.10)
        ag:SetScript("OnFinished", function() fs:Hide() end)
        popups[i] = { fs = fs, ag = ag }
    end

    local function ShowPopup(text, cx, cy, r, g, b)
        popupIdx = popupIdx % #popups + 1
        local p = popups[popupIdx]
        p.ag:Stop()
        p.fs:ClearAllPoints()
        p.fs:SetPoint("CENTER", grid, "TOPLEFT",
            (cx - 0.5) * CELL + 3, -((cy - 0.5) * CELL + 3))
        p.fs:SetText(text)
        if r then p.fs:SetTextColor(r, g, b, 1)
        else p.fs:SetTextColor(1, 0.85, 0.20, 1) end
        p.fs:SetAlpha(1)
        p.fs:Show()
        p.ag:Play()
    end

    -- ═════════════════════════════════════════════════════════
    -- EFFECTS: Level-up flash
    -- ═════════════════════════════════════════════════════════
    local lvlFlash = grid:CreateTexture(nil, "OVERLAY", nil, 5)
    lvlFlash:SetAllPoints()
    lvlFlash:SetColorTexture(1, 0.90, 0.30, 0)
    lvlFlash:Hide()

    local lvlFlashAG = lvlFlash:CreateAnimationGroup()
    local lfFade = lvlFlashAG:CreateAnimation("Alpha")
    lfFade:SetFromAlpha(0.28)
    lfFade:SetToAlpha(0)
    lfFade:SetDuration(0.50)
    lfFade:SetSmoothing("OUT")
    lvlFlashAG:SetScript("OnFinished", function() lvlFlash:Hide() end)

    local function PlayLevelUp()
        lvlFlashAG:Stop()
        lvlFlash:SetAlpha(0.28)
        lvlFlash:Show()
        lvlFlashAG:Play()
    end

    -- ═════════════════════════════════════════════════════════
    -- DRAW
    -- ═════════════════════════════════════════════════════════
    local function Draw()
        -- grid background
        for x = 1, COLS do
            for cy2 = 1, ROWS do
                local dark = (x + cy2) % 2 == 0
                if not alive then
                    cells[x][cy2]:SetColorTexture(
                        dark and 0.10 or 0.12, dark and 0.04 or 0.05,
                        dark and 0.04 or 0.05, 1)
                else
                    cells[x][cy2]:SetColorTexture(
                        dark and 0.060 or 0.075, dark and 0.068 or 0.082,
                        dark and 0.095 or 0.112, 1)
                end
            end
        end

        -- food (golden shimmer)
        if food and food[1] >= 1 and food[1] <= COLS
                and food[2] >= 1 and food[2] <= ROWS then
            local t = GetTime()
            local pulse   = 0.72 + 0.28 * math.sin(t * 5.5)
            local shimmer = 0.50 + 0.50 * math.sin(t * 11)
            cells[food[1]][food[2]]:SetColorTexture(
                0.95 * pulse,
                (0.68 + 0.10 * shimmer) * pulse,
                0.10 * pulse, 1)
        end

        -- snake
        local len = #snake
        for i = len, 1, -1 do
            local sx, sy = snake[i][1], snake[i][2]
            if sx >= 1 and sx <= COLS and sy >= 1 and sy <= ROWS then
                if i == 1 then
                    cells[sx][sy]:SetColorTexture(
                        math.min(acR + 0.18, 1),
                        math.min(acG + 0.18, 1),
                        math.min(acB + 0.18, 1), 1)
                elseif i == 2 then
                    cells[sx][sy]:SetColorTexture(
                        acR * 0.88 + 0.05, acG * 0.90 + 0.05,
                        acB * 0.85 + 0.03, 1)
                else
                    local pct  = (i - 2) / math.max(len - 2, 1)
                    local fade = 1 - pct * 0.75
                    cells[sx][sy]:SetColorTexture(
                        acR * fade * 0.55 + 0.04,
                        acG * fade * 0.72 + 0.05 * (1 - pct),
                        acB * fade * 0.48 + 0.02, 1)
                end
            end
        end

        -- header: score (animated counter done in OnUpdate)
        local ds = math.floor(displayScore)
        local hs = GetHS()
        if not alive then
            local isNew = SaveHS(score)
            hs = GetHS()
            local tag = isNew and "  |cff00ff88NEW RECORD!|r" or ""
            scoreTxt:SetText(string.format("|cffff6666%d pts|r%s", score, tag))
        elseif started then
            scoreTxt:SetText("|cffffffff" .. ds .. " pts|r")
        else
            scoreTxt:SetText("")
        end

        -- header: rank
        local ri, rank = GetRank(score)
        if started or not alive then
            rankTxt:SetText("|cff" .. rank.hex .. rank.name .. "|r")
        else
            rankTxt:SetText("")
        end

        -- header: speed bar
        local speedPct = math.max(0, math.min(1,
            (BASE_SPEED - speed) / (BASE_SPEED - MIN_SPEED)))
        speedBar:SetWidth(math.max(1, 80 * speedPct))
        if started or not alive then
            speedLabel:SetText(string.format("Speed %d%%", speedPct * 100))
        else
            speedLabel:SetText("")
        end

        -- footer
        if hsTxt then
            hsTxt:SetText(string.format(
                "High Score: |cffe6cc80%d|r pts", hs))
        end
        if statsTxt then
            local st = GetStats()
            statsTxt:SetText(string.format(
                "Games: |cffffffff%d|r  |  Food: |cffffffff%d|r  |  Longest: |cffffffff%d|r",
                st.played, st.food, st.longest))
        end
    end

    -- ═════════════════════════════════════════════════════════
    -- PLACE FOOD
    -- ═════════════════════════════════════════════════════════
    local function PlaceFood()
        local occ = {}
        for _, seg in ipairs(snake) do occ[seg[1] * 1000 + seg[2]] = true end
        if #snake >= COLS * ROWS then food = nil; return end
        for _ = 1, 999 do
            local fx, fy = math.random(1, COLS), math.random(1, ROWS)
            if not occ[fx * 1000 + fy] then food = { fx, fy }; return end
        end
        food = nil
    end
    PlaceFood()

    -- ═════════════════════════════════════════════════════════
    -- DIE (extracted so wall + self share the same logic)
    -- ═════════════════════════════════════════════════════════
    local function Die()
        alive = false
        local _, rank = GetRank(score)
        local isNew = SaveHS(score)
        local hs    = GetHS()
        local tag   = isNew and "\n|cff00ff88NEW RECORD!|r" or ""

        local st = GetStats()
        st.played = st.played + 1
        if #snake > st.longest then st.longest = #snake end

        ShowOverlay(
            "|cffff5555Game Over|r",
            string.format("|cffffffff%d|r pts   |cff%s%s|r   Best: |cffe6cc80%d|r%s",
                score, rank.hex, rank.name, hs, tag),
            "Click or press R to play again",
            true)
        PlayDeathFlash()
        shakeAG:Stop(); shakeAG:Play()
        Draw()
    end

    -- ═════════════════════════════════════════════════════════
    -- TICK
    -- ═════════════════════════════════════════════════════════
    local function Tick(dt)
        if not alive or paused or not started then return end
        elapsed = elapsed + dt
        if elapsed < speed then return end
        elapsed = elapsed - speed

        dir[1], dir[2] = nextDir[1], nextDir[2]
        local hx = snake[1][1] + dir[1]
        local hy = snake[1][2] + dir[2]

        -- wall
        if hx < 1 or hx > COLS or hy < 1 or hy > ROWS then
            Die(); return
        end

        -- self
        for i = 1, #snake - 1 do
            if snake[i][1] == hx and snake[i][2] == hy then
                Die(); return
            end
        end

        -- move
        table.insert(snake, 1, { hx, hy })

        -- eat?
        if food and hx == food[1] and hy == food[2] then
            score = score + 10
            speed = math.max(MIN_SPEED, speed - SPEED_DEC)
            ShowPopup("+10", food[1], food[2])

            -- level up check
            local newRI, newRank = GetRank(score)
            if newRI > prevRankIdx then
                prevRankIdx = newRI
                PlayLevelUp()
                ShowPopup("|cff" .. newRank.hex .. newRank.name .. "!|r",
                    math.floor(COLS / 2), math.floor(ROWS / 2),
                    1, 1, 1)
            end

            -- stats
            local st = GetStats()
            st.food = st.food + 1
            if #snake > st.longest then st.longest = #snake end

            PlaceFood()
        else
            table.remove(snake)
        end

        Draw()
    end

    -- ═════════════════════════════════════════════════════════
    -- RESTART
    -- ═════════════════════════════════════════════════════════
    local function DoRestart(autoStart)
        InitState()
        PlaceFood()
        if autoStart then
            started = true
            HideOverlay()
        else
            ShowOverlay(
                "|cff" .. acHex .. "Click to Play|r",
                "Arrow / WASD to steer  |  Space = pause",
                "High Score: |cffe6cc80" .. GetHS() .. "|r pts",
                true)
        end
        Draw()
    end

    -- ═════════════════════════════════════════════════════════
    -- KEYBOARD (invisible EditBox)
    -- ═════════════════════════════════════════════════════════
    local keyBox = CreateFrame("EditBox", nil, grid)
    keyBox:SetSize(1, 1)
    keyBox:SetPoint("CENTER")
    keyBox:SetAutoFocus(false)
    keyBox:SetFontObject(GameFontNormalSmall)
    keyBox:SetAlpha(0)
    keyBox:SetMaxLetters(1)
    keyBox:SetScript("OnTextChanged", function(self) self:SetText("") end)
    keyBox:SetScript("OnEnterPressed", function() end)
    keyBox:SetScript("OnTabPressed",   function() end)
    panel._snakeKeyBox = keyBox

    keyBox:SetScript("OnKeyDown", function(_, key)
        -- direction: check nextDir (not dir!) to prevent 180-degree turn
        if key == "UP" or key == "W" then
            if nextDir[2] ~= 1 then nextDir = { 0, -1 } end
            if not started and alive then started = true; HideOverlay() end
        elseif key == "DOWN" or key == "S" then
            if nextDir[2] ~= -1 then nextDir = { 0, 1 } end
            if not started and alive then started = true; HideOverlay() end
        elseif key == "LEFT" or key == "A" then
            if nextDir[1] ~= 1 then nextDir = { -1, 0 } end
            if not started and alive then started = true; HideOverlay() end
        elseif key == "RIGHT" or key == "D" then
            if nextDir[1] ~= -1 then nextDir = { 1, 0 } end
            if not started and alive then started = true; HideOverlay() end
        elseif key == "SPACE" then
            if started and alive then
                paused = not paused
                if paused then
                    ShowOverlay("|cffffcc44Paused|r",
                        "Space or click to resume", nil, true)
                else
                    HideOverlay()
                end
                Draw()
            end
        elseif key == "R" then
            DoRestart(false)
        end
    end)

    -- focus tracking: auto-pause on focus loss
    keyBox:SetScript("OnEditFocusGained", function()
        hasFocus = true
        if started and alive and paused then
            paused = false; HideOverlay(); Draw()
        end
    end)

    keyBox:SetScript("OnEditFocusLost", function()
        hasFocus = false
        if started and alive and not paused then
            paused = true
            ShowOverlay("|cffffcc44Paused|r",
                "Click to resume", nil, true)
            Draw()
        end
    end)

    keyBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)

    -- ═════════════════════════════════════════════════════════
    -- GRID CLICK
    -- ═════════════════════════════════════════════════════════
    grid:EnableMouse(true)
    grid:SetScript("OnMouseDown", function()
        keyBox:SetFocus()
        if not alive then
            DoRestart(true)
        elseif not started then
            started = true
            HideOverlay()
        elseif paused then
            paused = false
            HideOverlay()
            Draw()
        end
    end)

    -- ═════════════════════════════════════════════════════════
    -- GAME LOOP
    -- ═════════════════════════════════════════════════════════
    grid:SetScript("OnUpdate", function(_, dt)
        Tick(dt)

        -- smooth score counter
        if displayScore < score then
            displayScore = math.min(score, displayScore + dt * 180)
            if alive and started then
                scoreTxt:SetText("|cffffffff" .. math.floor(displayScore) .. " pts|r")
            end
        end

        -- pulse food while idle / paused
        if food and alive and (paused or not started) then
            if food[1] >= 1 and food[1] <= COLS
                    and food[2] >= 1 and food[2] <= ROWS then
                local t   = GetTime()
                local p   = 0.72 + 0.28 * math.sin(t * 5.5)
                local shm = 0.50 + 0.50 * math.sin(t * 11)
                cells[food[1]][food[2]]:SetColorTexture(
                    0.95 * p, (0.68 + 0.10 * shm) * p, 0.10 * p, 1)
            end
        end
    end)

    Draw()
    y = y + GAME_H + 14

    -- ═════════════════════════════════════════════════════════
    -- FOOTER
    -- ═════════════════════════════════════════════════════════
    -- high score
    local row1 = CreateFrame("Frame", nil, sc)
    row1:SetHeight(20)
    row1:SetPoint("TOPLEFT", 10, -y)
    row1:SetPoint("TOPRIGHT", -10, -y)
    hsTxt = row1:CreateFontString(nil, "OVERLAY")
    SF(hsTxt, FONT, 11, "")
    hsTxt:SetPoint("LEFT", 4, 0)
    hsTxt:SetTextColor(unpack(TEXT_SECONDARY))
    hsTxt:SetText(string.format("High Score: |cffe6cc80%d|r pts", GetHS()))
    y = y + 20

    -- stats
    local row2 = CreateFrame("Frame", nil, sc)
    row2:SetHeight(18)
    row2:SetPoint("TOPLEFT", 10, -y)
    row2:SetPoint("TOPRIGHT", -10, -y)
    statsTxt = row2:CreateFontString(nil, "OVERLAY")
    SF(statsTxt, FONT, 9, "")
    statsTxt:SetPoint("LEFT", 4, 0)
    statsTxt:SetTextColor(unpack(TEXT_DIM))
    local st = GetStats()
    statsTxt:SetText(string.format(
        "Games: |cffffffff%d|r  |  Food: |cffffffff%d|r  |  Longest: |cffffffff%d|r",
        st.played, st.food, st.longest))
    y = y + 18

    -- controls hint
    local row3 = CreateFrame("Frame", nil, sc)
    row3:SetHeight(16)
    row3:SetPoint("TOPLEFT", 10, -y)
    row3:SetPoint("TOPRIGHT", -10, -y)
    local ctrlTxt = row3:CreateFontString(nil, "OVERLAY")
    SF(ctrlTxt, FONT, 9, "")
    ctrlTxt:SetPoint("LEFT", 4, 0)
    ctrlTxt:SetTextColor(unpack(TEXT_DIM))
    ctrlTxt:SetText("Arrow / WASD = steer  |  Space = pause  |  R = restart  |  ESC = unfocus")
    y = y + 22

    sc:SetHeight(y + 20)
end

--- Tab: Profiles ---

-- ── Import / export of a profile as text ───────────────────────────────────
-- The window is the tools' own kind (Modules/Tools): draggable, in the Epic /
-- glass look. One text box serves both ways: export fills it and selects the
-- text for Ctrl+C; import takes what is pasted into it. The logic is
-- Core/ProfileShare.lua.
local SHARE_ERRORS = {
    empty   = "Nothing to import.",
    format  = "This is not an exported profile.",
    damaged = "The text is damaged (checksum does not match).",
    long    = "The text is too long.",
}

function Config:ShowProfileShare(mode)
    local Tools, PS = EDM.Tools, EDM.ProfileShare
    if not (Tools and PS) then return end

    local f = self._shareFrame
    if not f then
        f = Tools:NewWindow("ProfileShare", "Import / Export", 540, 330)
        f:SetFrameStrata("FULLSCREEN_DIALOG")
        self._shareFrame = f

        f.info = f.body:CreateFontString(nil, "OVERLAY")
        Tools.SetFont(f.info, 10, "")
        f.info:SetPoint("TOPLEFT", 12, -8)
        f.info:SetPoint("TOPRIGHT", -12, -8)
        f.info:SetJustifyH("LEFT")
        f.info:SetWordWrap(true)
        f.info:SetTextColor(0.70, 0.74, 0.82, 1)

        f.editBg = CreateFrame("Frame", nil, f.body, "BackdropTemplate")
        f.editBg:SetPoint("TOPLEFT", 10, -48)
        f.editBg:SetPoint("BOTTOMRIGHT", -10, 78)
        f.editBg:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 } })
        f.editBg:SetBackdropColor(0.02, 0.02, 0.03, 0.9)
        f.editBg:SetBackdropBorderColor(0.24, 0.27, 0.37, 0.9)

        f.scroll = CreateFrame("ScrollFrame", "EDMProfileShareScroll", f.editBg, "UIPanelScrollFrameTemplate")
        f.scroll:SetPoint("TOPLEFT", 6, -6)
        f.scroll:SetPoint("BOTTOMRIGHT", -26, 6)
        f.edit = CreateFrame("EditBox", nil, f.scroll)
        f.edit:SetMultiLine(true)
        f.edit:SetAutoFocus(false)
        f.edit:SetMaxLetters(0)
        Tools.SetFont(f.edit, 10, "")
        f.edit:SetTextColor(0.90, 0.92, 0.96, 1)
        f.edit:SetWidth(470)
        f.scroll:SetScrollChild(f.edit)
        f.edit:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
        f.scroll:SetScript("OnMouseDown", function() f.edit:SetFocus() end)

        f.nameLabel = f.body:CreateFontString(nil, "OVERLAY")
        Tools.SetFont(f.nameLabel, 10, "")
        f.nameLabel:SetPoint("BOTTOMLEFT", 12, 54)
        f.nameLabel:SetTextColor(0.70, 0.74, 0.82, 1)
        f.nameLabel:SetText(L("New profile name (optional)"))

        f.nameBox = CreateFrame("EditBox", nil, f.body, "BackdropTemplate")
        f.nameBox:SetSize(200, 22)
        f.nameBox:SetPoint("LEFT", f.nameLabel, "RIGHT", 10, 0)
        f.nameBox:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 } })
        f.nameBox:SetBackdropColor(unpack(INPUT_BG))
        f.nameBox:SetBackdropBorderColor(unpack(DROPDOWN_BORDER))
        Tools.SetFont(f.nameBox, 10, "")
        f.nameBox:SetTextColor(unpack(TEXT_PRIMARY))
        f.nameBox:SetTextInsets(6, 6, 0, 0)
        f.nameBox:SetAutoFocus(false)
        f.nameBox:SetMaxLetters(30)
        f.nameBox:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)

        f.status = f.body:CreateFontString(nil, "OVERLAY")
        Tools.SetFont(f.status, 10, "")
        f.status:SetPoint("BOTTOMLEFT", 12, 12)
        f.status:SetPoint("BOTTOMRIGHT", -150, 12)
        f.status:SetJustifyH("LEFT")
        f.status:SetWordWrap(true)

        f.action = Tools.NewButton(f.body, "", 130)
        f.action:SetPoint("BOTTOMRIGHT", -10, 8)
    end

    local function say(text, ok)
        f.status:SetText(text or "")
        if ok == true then f.status:SetTextColor(0.40, 0.90, 0.55, 1)
        elseif ok == false then f.status:SetTextColor(1.00, 0.45, 0.40, 1)
        else f.status:SetTextColor(0.70, 0.74, 0.82, 1) end
    end

    f._mode = mode
    f.nameBox:SetText("")
    if mode == "export" then
        f.title:SetText(L("Export Profile"))
        f.info:SetText(L("Copy the text (Ctrl+C) and keep it or send it on. Window positions and history are not included."))
        f.nameLabel:Hide(); f.nameBox:Hide()
        f.action.label:SetText(L("Select all"))
        f.action:SetScript("OnClick", function() f.edit:SetFocus(); f.edit:HighlightText() end)
        local text, n = PS:Export()
        f.edit:SetText(text or "")
        if text then
            say(string.format(L("Exported %d settings."), n), true)
        else
            say(L("Nothing to export."), false)
        end
        f:Show()
        f.edit:SetFocus()
        f.edit:HighlightText()
    else
        f.title:SetText(L("Import Profile"))
        f.info:SetText(L("Paste an exported text below. It is applied to the current profile, or to a new one if you give a name."))
        f.nameLabel:Show(); f.nameBox:Show()
        f.action.label:SetText(L("Import"))
        f.edit:SetText("")
        say("", nil)
        f.action:SetScript("OnClick", function()
            local text = f.edit:GetText()
            local payload, why = PS:Decode(text)
            if not payload then
                say(L(SHARE_ERRORS[why] or SHARE_ERRORS.format), false)
                return
            end
            -- a new profile first, but only now that the text is known to be good
            local name = (f.nameBox:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
            local db = EDM.db
            if name ~= "" and db then
                for _, p in ipairs(db.GetProfiles and db:GetProfiles() or {}) do
                    if p == name then
                        say(L("Profile already exists"), false)
                        return
                    end
                end
                local made
                if db.CreateProfile then
                    made = db:CreateProfile(name)
                    if made and db.SetProfile then made = db:SetProfile(name) end
                elseif db.SetProfile then
                    made = pcall(db.SetProfile, db, name)
                end
                if not made then
                    say(L("Failed to create profile."), false)
                    return
                end
            end
            local ok, info = PS:Import(text)
            if not ok then
                say(L(SHARE_ERRORS[info] or SHARE_ERRORS.format), false)
                return
            end
            PS:Refresh()
            say(string.format(L("Imported %d settings (%d skipped)."), info.applied, info.skipped), true)
            local idx = Config:FindTabIndex("BuildProfilesTab")
            C_Timer.After(0.1, function()
                if Config.quickPanel and Config.quickPanel:IsShown() then
                    if Config.RecolorPanel then pcall(Config.RecolorPanel, Config) end
                    Config:SelectTab(idx or 1)
                end
            end)
        end)
        f:Show()
        f.edit:SetFocus()
    end
end

function Config:BuildProfilesTab()
    local panel = self.quickPanel
    local y = 0
    local db = EDM.db
    if not db then return end

    local currentName = db.GetCurrentProfile and db:GetCurrentProfile() or "Default"
    local profileList = db.GetProfiles and db:GetProfiles() or {"Default"}
    local charKey = db._charKey or "Unknown"

    local profileMap = {}
    for _, p in ipairs(profileList) do profileMap[p] = p end

    -- ── Helper: styled button ──
    local function MakeButton(parent, w, h, text, r, g, b, textR, textG, textB)
        local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
        btn:SetSize(w, h)
        btn:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = {left = 1, right = 1, top = 1, bottom = 1}
        })
        btn:SetBackdropColor(r, g, b, 0.55)
        btn:SetBackdropBorderColor(r + 0.08, g + 0.08, b + 0.08, 0.40)
        local label = btn:CreateFontString(nil, "OVERLAY")
        SF(label, FONT, 10, "")
        label:SetPoint("CENTER")
        label:SetText(text)
        label:SetTextColor(textR or 0.9, textG or 0.95, textB or 1, 1)
        btn:SetScript("OnEnter", function(self) self:SetBackdropColor(r + 0.08, g + 0.08, b + 0.08, 0.75) end)
        btn:SetScript("OnLeave", function(self) self:SetBackdropColor(r, g, b, 0.55) end)
        return btn
    end

    -- ── Active Profile ──
    do
        local row = CreateFrame("Frame", nil, panel.scrollChild)
        row:SetHeight(38)
        row:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 6, -y)
        row:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -6, -y)
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()
        row.bg:SetColorTexture(BG_CARD[1], BG_CARD[2], BG_CARD[3], 0.55)

        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(16, 16)
        icon:SetPoint("LEFT", 10, 0)
        icon:SetTexture("Interface\\RAIDFRAME\\ReadyCheck-Ready")

        local title = row:CreateFontString(nil, "OVERLAY")
        SF(title, FONT, 11, "")
        title:SetPoint("LEFT", icon, "RIGHT", 6, 0)
        title:SetTextColor(0.40, 0.90, 0.55, 1)
        title:SetText(currentName)

        local charInfo = row:CreateFontString(nil, "OVERLAY")
        SF(charInfo, FONT, 9, "")
        charInfo:SetPoint("RIGHT", -10, 0)
        charInfo:SetTextColor(TEXT_SECONDARY[1], TEXT_SECONDARY[2], TEXT_SECONDARY[3], 0.8)
        charInfo:SetText(charKey)

        y = y + 42
    end

    -- ── Switch Profile (dropdown) ──
    do
        local label = panel.scrollChild:CreateFontString(nil, "OVERLAY")
        SF(label, FONT, 10, "")
        label:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -y)
        label:SetTextColor(unpack(TEXT_SECONDARY))
        label:SetText(L("Switch Profile"))
        y = y + 18

        y = y + self:CreateDropdownRow(y, "",
            function() return currentName end,
            function(val)
                if val ~= currentName and db.SetProfile then
                    local ok, err = db:SetProfile(val)
                    if ok then
                        C_Timer.After(0.1, function() Config:SelectTab(Config:FindTabIndex("BuildProfilesTab") or 1) end)
                    else
                        StaticPopup_Show("EDM_PROFILE_ERROR", err or L("Unknown error"))
                    end
                end
            end,
            profileMap
        )
        y = y + 6
    end

    -- ── Separator ──
    do
        local sep = panel.scrollChild:CreateTexture(nil, "ARTWORK")
        sep:SetHeight(1)
        sep:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -y)
        sep:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -14, -y)
        sep:SetColorTexture(unpack(DIVIDER_MED))
        y = y + 10
    end

    -- ── Create New Profile ──
    do
        local label = panel.scrollChild:CreateFontString(nil, "OVERLAY")
        SF(label, FONT, 10, "")
        label:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -y)
        label:SetTextColor(unpack(TEXT_SECONDARY))
        label:SetText(L("Create New Profile"))
        y = y + 18

        local row = CreateFrame("Frame", nil, panel.scrollChild)
        row:SetHeight(28)
        row:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 6, -y)
        row:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -6, -y)

        local nameBox = CreateFrame("EditBox", nil, row, "BackdropTemplate")
        nameBox:SetSize(180, 24)
        nameBox:SetPoint("LEFT", 8, 0)
        nameBox:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = {left = 1, right = 1, top = 1, bottom = 1}
        })
        nameBox:SetBackdropColor(unpack(INPUT_BG))
        nameBox:SetBackdropBorderColor(unpack(DROPDOWN_BORDER))
        SF(nameBox, FONT, 10, "")
        nameBox:SetTextColor(unpack(TEXT_PRIMARY))
        nameBox:SetTextInsets(6, 6, 0, 0)
        nameBox:SetAutoFocus(false)
        nameBox:SetMaxLetters(30)
        nameBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

        local placeholder = nameBox:CreateFontString(nil, "OVERLAY")
        SF(placeholder, FONT, 10, "")
        placeholder:SetPoint("LEFT", 6, 0)
        placeholder:SetTextColor(unpack(TEXT_DIM))
        placeholder:SetText(L("Profile name..."))
        nameBox:SetScript("OnTextChanged", function(self)
            placeholder:SetShown(self:GetText() == "")
        end)

        local createBtn = MakeButton(row, 70, 24, L("Create"), 0.15, 0.45, 0.25, 0.80, 1.0, 0.85)
        createBtn:SetPoint("LEFT", nameBox, "RIGHT", 8, 0)
        createBtn:SetScript("OnClick", function()
            local name = nameBox:GetText():trim()
            if name == "" then return end

            -- Duplicate guard (works for both profile backends).
            if db.GetProfiles then
                for _, p in ipairs(db:GetProfiles()) do
                    if p == name then
                        StaticPopup_Show("EDM_PROFILE_ERROR", L("Profile already exists") or "Profile already exists")
                        return
                    end
                end
            end

            local ok, err
            if db.CreateProfile then
                -- Retail uses a custom profile system with CreateProfile().
                ok, err = db:CreateProfile(name)
            elseif db.SetProfile then
                -- Classic/TBC/Wrath/MoP use stock AceDB-3.0, which has NO
                -- CreateProfile — SetProfile() creates the profile on first use
                -- (and switches to it). This is the fix: the button used to call
                -- the missing CreateProfile and silently do nothing.
                ok = pcall(db.SetProfile, db, name)
                if not ok then err = L("Failed to create profile.") end
            end

            if ok then
                nameBox:SetText("")
                nameBox:ClearFocus()
                C_Timer.After(0.1, function() Config:SelectTab(Config:FindTabIndex("BuildProfilesTab") or 1) end)
            else
                StaticPopup_Show("EDM_PROFILE_ERROR", err or L("Failed to create profile."))
            end
        end)
        nameBox:SetScript("OnEnterPressed", function() createBtn:Click() end)

        y = y + 34
    end

    -- ── Separator ──
    do
        local sep = panel.scrollChild:CreateTexture(nil, "ARTWORK")
        sep:SetHeight(1)
        sep:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -y)
        sep:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -14, -y)
        sep:SetColorTexture(unpack(DIVIDER_MED))
        y = y + 10
    end

    -- ── Copy From ──
    do
        local label = panel.scrollChild:CreateFontString(nil, "OVERLAY")
        SF(label, FONT, 10, "")
        label:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -y)
        label:SetTextColor(unpack(TEXT_SECONDARY))
        label:SetText(L("Copy Settings From"))
        y = y + 18

        -- Build map excluding current profile
        local copyMap = {}
        local copyCount = 0
        for _, p in ipairs(profileList) do
            if p ~= currentName then
                copyMap[p] = p
                copyCount = copyCount + 1
            end
        end

        if copyCount > 0 then
            y = y + self:CreateDropdownRow(y, "",
                function() return L("Select profile...") end,
                function(val)
                    if val and val ~= L("Select profile...") and db.CopyProfile then
                        local ok, err = db:CopyProfile(val)
                        if ok then
                            C_Timer.After(0.1, function() Config:SelectTab(Config:FindTabIndex("BuildProfilesTab") or 1) end)
                        else
                            StaticPopup_Show("EDM_PROFILE_ERROR", err or L("Failed to copy profile."))
                        end
                    end
                end,
                copyMap
            )
        else
            local none = panel.scrollChild:CreateFontString(nil, "OVERLAY")
            SF(none, FONT, 9, "")
            none:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -y)
            none:SetTextColor(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 0.6)
            none:SetText(L("No other profiles to copy from"))
            y = y + 20
        end
        y = y + 6
    end

    -- ── Separator ──
    do
        local sep = panel.scrollChild:CreateTexture(nil, "ARTWORK")
        sep:SetHeight(1)
        sep:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -y)
        sep:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -14, -y)
        sep:SetColorTexture(unpack(DIVIDER_MED))
        y = y + 10
    end

    -- ── Delete Profile ──
    do
        local label = panel.scrollChild:CreateFontString(nil, "OVERLAY")
        SF(label, FONT, 10, "")
        label:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -y)
        label:SetTextColor(unpack(TEXT_SECONDARY))
        label:SetText(L("Delete Profile"))
        y = y + 18

        -- Build deletable map (exclude current + Default)
        local delMap = {}
        local delCount = 0
        for _, p in ipairs(profileList) do
            if p ~= currentName and p ~= "Default" then
                delMap[p] = p
                delCount = delCount + 1
            end
        end

        if delCount > 0 then
            -- We need a selected value holder
            local selectedDelete = nil

            y = y + self:CreateDropdownRow(y, "",
                function() return selectedDelete or L("Select profile...") end,
                function(val)
                    selectedDelete = val
                end,
                delMap
            )

            local delBtn = MakeButton(panel.scrollChild, 80, 24, L("Delete"), 0.50, 0.12, 0.12, 1, 0.65, 0.65)
            delBtn:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -y)
            delBtn:SetScript("OnClick", function()
                if selectedDelete and selectedDelete ~= L("Select profile...") and db.DeleteProfile then
                    local pn = selectedDelete
                    local ok, err = db:DeleteProfile(pn)
                    if ok then
                        C_Timer.After(0.1, function() Config:SelectTab(Config:FindTabIndex("BuildProfilesTab") or 1) end)
                    else
                        StaticPopup_Show("EDM_PROFILE_ERROR", err or L("Failed to delete profile."))
                    end
                end
            end)
            y = y + 30
        else
            local none = panel.scrollChild:CreateFontString(nil, "OVERLAY")
            SF(none, FONT, 9, "")
            none:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -y)
            none:SetTextColor(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 0.6)
            none:SetText(L("No profiles to delete"))
            y = y + 20
        end
        y = y + 6
    end

    -- ── Separator ──
    do
        local sep = panel.scrollChild:CreateTexture(nil, "ARTWORK")
        sep:SetHeight(1)
        sep:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -y)
        sep:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -14, -y)
        sep:SetColorTexture(unpack(DIVIDER_MED))
        y = y + 10
    end

    -- ── Import / Export ──
    do
        local label = panel.scrollChild:CreateFontString(nil, "OVERLAY")
        SF(label, FONT, 10, "")
        label:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -y)
        label:SetTextColor(unpack(TEXT_SECONDARY))
        label:SetText(L("Import / Export"))
        y = y + 18

        local note = panel.scrollChild:CreateFontString(nil, "OVERLAY")
        SF(note, FONT, 9, "")
        note:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -y)
        note:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -14, -y)
        note:SetJustifyH("LEFT")
        note:SetWordWrap(true)
        note:SetTextColor(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 0.9)
        note:SetText(L("Turn the current profile into a text you can keep or send, or load such a text."))
        y = y + 30

        local exportBtn = MakeButton(panel.scrollChild, 120, 26, L("Export"), 0.15, 0.35, 0.55, 0.85, 0.95, 1.0)
        exportBtn:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -y)
        exportBtn:SetScript("OnClick", function() Config:ShowProfileShare("export") end)
        local importBtn = MakeButton(panel.scrollChild, 120, 26, L("Import"), 0.15, 0.45, 0.25, 0.80, 1.0, 0.85)
        importBtn:SetPoint("LEFT", exportBtn, "RIGHT", 8, 0)
        importBtn:SetScript("OnClick", function() Config:ShowProfileShare("import") end)
        y = y + 40
    end

    -- ── Separator ──
    do
        local sep = panel.scrollChild:CreateTexture(nil, "ARTWORK")
        sep:SetHeight(1)
        sep:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -y)
        sep:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -14, -y)
        sep:SetColorTexture(unpack(DIVIDER_MED))
        y = y + 10
    end

    -- ── Reset to Defaults ──

    do
        local resetBtn = MakeButton(panel.scrollChild, 200, 26, L("Reset Current to Defaults"), 0.50, 0.35, 0.10, 1, 0.85, 0.55)
        resetBtn:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -y)
        resetBtn:SetScript("OnClick", function()
            if db.ResetProfile then
                db:ResetProfile()
                C_Timer.After(0.1, function() Config:SelectTab(Config:FindTabIndex("BuildProfilesTab") or 1) end)
            end
        end)
        y = y + 34
    end

    panel.scrollChild:SetHeight(y + 20)
end

--- Tab: Language ---

function Config:BuildLanguageTab()
    local panel = self.quickPanel
    local y = 0
    local h, open

    h, open = self:CreateSection(y, "lang_pick", L("Addon Language"), true)
    y = y + h
    if open then
        local opts = {
            ["auto"] = "Auto (Client Locale)",
            ["enUS"] = "English (enUS)",
            ["deDE"] = "Deutsch (deDE)",
            ["esES"] = "Español (esES)",
            ["itIT"] = "Italiano (itIT)",
            ["ruRU"] = "Русский (ruRU)",
            ["zhCN"] = "简体中文 (zhCN)",
            ["zhTW"] = "繁體中文 (zhTW)",
        }
        y = y + self:CreateDropdownRow(y, L("Language"),
            function() return EDM.db.profile.language or "enUS" end,
            function(v)
                EDM.db.profile.language = v
                -- Rebuild EpicDamageMeter_Locale in place (same table reference,
                -- so any cached `local L = EpicDamageMeter_Locale` keeps working).
                if _G.EpicDamageMeter_ApplyLocale then
                    local code = v
                    if not code or code == "auto" then code = GetLocale and GetLocale() or "enUS" end
                    _G.EpicDamageMeter_ApplyLocale(code)
                end
                -- Pick a font that can render the new locale's glyphs.
                if Config._ResolveFONT then Config._ResolveFONT() end
                -- Re-apply that font to the live tracker windows too.
                if EDM.UI and EDM.UI.RefreshLocaleFonts then
                    pcall(EDM.UI.RefreshLocaleFonts, EDM.UI)
                end
                -- Refresh the sidebar tab labels (set at panel-creation time).
                local p = Config.quickPanel
                if p and p.navBtns then
                    for i, btn in ipairs(p.navBtns) do
                        local cat = p.categories and p.categories[i]
                        if cat and btn.label then
                            -- Re-set the font with the new locale-appropriate path so
                            -- Cyrillic / CJK glyphs actually render instead of boxes.
                            local _, sz, fl = btn.label:GetFont()
                            pcall(btn.label.SetFont, btn.label, FONT, sz or 12, fl or "")
                            btn.label:SetText(L(cat.name))
                        end
                    end
                end
                -- Refresh title bar + subtitle fonts too
                if p and p.titleBar then
                    if p.titleBar.title then
                        local _, sz, fl = p.titleBar.title:GetFont()
                        pcall(p.titleBar.title.SetFont, p.titleBar.title, FONT, sz or 14, fl or "OUTLINE")
                    end
                    if p.titleBar.subtitle then
                        local _, sz, fl = p.titleBar.subtitle:GetFont()
                        pcall(p.titleBar.subtitle.SetFont, p.titleBar.subtitle, FONT, sz or 11, fl or "")
                    end
                end
                -- Rebuild the currently visible tab so its labels re-resolve through L().
                if p and p.selectedTab then
                    Config:SelectTab(p.selectedTab)
                end
            end,
            opts)
    end

    -- Info card
    h, open = self:CreateSection(y, "lang_info", L("About"), true)
    y = y + h
    if open then
        local card = CreateFrame("Frame", nil, panel.scrollChild, "BackdropTemplate")
        card:SetHeight(78)
        card:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 14, -y)
        card:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -14, -y)
        card.bg = card:CreateTexture(nil, "BACKGROUND")
        card.bg:SetAllPoints()
        card.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
        card.bg:SetVertexColor(BG_CARD[1], BG_CARD[2], BG_CARD[3], 0.55)
        card.text = card:CreateFontString(nil, "OVERLAY")
        SF(card.text, FONT, 11, "")
        card.text:SetPoint("TOPLEFT", 14, -10)
        card.text:SetPoint("BOTTOMRIGHT", -14, 10)
        card.text:SetJustifyH("LEFT")
        card.text:SetJustifyV("TOP")
        card.text:SetTextColor(unpack(TEXT_SECONDARY))
        card.text:SetText(L("LANG_INFO_TEXT"))
        y = y + 84

        -- Reload button
        local reload = CreateFrame("Button", nil, panel.scrollChild, "BackdropTemplate")
        reload:SetSize(160, 26)
        reload:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 18, -y)
        reload.bg = reload:CreateTexture(nil, "BACKGROUND")
        reload.bg:SetAllPoints()
        reload.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
        reload.bg:SetVertexColor(ACCENT.r, ACCENT.g, ACCENT.b, 0.65)
        reload.label = reload:CreateFontString(nil, "OVERLAY")
        SF(reload.label, FONT, 11, "")
        reload.label:SetPoint("CENTER")
        reload.label:SetText(L("Reload UI now"))
        reload.label:SetTextColor(1, 1, 1, 1)
        reload:SetScript("OnClick", function() ReloadUI() end)
        y = y + 36
    end

    panel.scrollChild:SetHeight(y + 20)
end

--- Tab: Credits ---

function Config:BuildCreditsTab()
    local panel = self.quickPanel
    local y = 0
    local h

    h = self:CreateSection(y, "dev", L("Developer"), true)
    y = y + h

    local devCard = CreateFrame("Frame", nil, panel.scrollChild, "BackdropTemplate")
    devCard:SetHeight(70)
    devCard:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 6, -y)
    devCard:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -6, -y)
    devCard:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
    devCard:SetBackdropColor(BG_CARD[1], BG_CARD[2], BG_CARD[3], BG_CARD[4])
    devCard:SetBackdropBorderColor(BG_CARD_BORDER[1], BG_CARD_BORDER[2], BG_CARD_BORDER[3], BG_CARD_BORDER[4])

    devCard.icon = devCard:CreateTexture(nil, "ARTWORK")
    devCard.icon:SetSize(48, 48)
    devCard.icon:SetPoint("LEFT", 14, 0)
    devCard.icon:SetTexture(ICON_PATH .. "icon_credit_dev")
    -- white line art: takes the colour of the name next to it
    devCard.icon:SetVertexColor(0.70, 0.53, 1.00, 1)

    devCard.name = devCard:CreateFontString(nil, "OVERLAY")
    SF(devCard.name, FONT, 15, "")
    devCard.name:SetPoint("TOPLEFT", devCard.icon, "TOPRIGHT", 14, -6)
    devCard.name:SetText("|cffb388ffJugoBetrugoTV|r")

    devCard.role = devCard:CreateFontString(nil, "OVERLAY")
    SF(devCard.role, FONT, 10, "")
    devCard.role:SetPoint("TOPLEFT", devCard.name, "BOTTOMLEFT", 0, -4)
    devCard.role:SetTextColor(unpack(TEXT_SECONDARY))
    devCard.role:SetText("Creator & Lead Developer")

    y = y + 78

    h = self:CreateSection(y, "community", L("Community"), true)
    y = y + h

    local function MakeLinkCard(yOff, bgColor, iconPath, text, isCustomIcon, tint)
        local card = CreateFrame("Frame", nil, panel.scrollChild, "BackdropTemplate")
        card:SetHeight(30)
        card:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 6, -yOff)
        card:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -6, -yOff)
        card:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8"})
        card:SetBackdropColor(unpack(bgColor))

        card.icon = card:CreateTexture(nil, "ARTWORK")
        card.icon:SetSize(18, 18)
        card.icon:SetPoint("LEFT", 12, 0)
        card.icon:SetTexture(iconPath)
        if not isCustomIcon then
            card.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        end
        if tint then card.icon:SetVertexColor(tint[1], tint[2], tint[3], 1) end

        card.label = card:CreateFontString(nil, "OVERLAY")
        SF(card.label, FONT, 10, "")
        card.label:SetPoint("LEFT", card.icon, "RIGHT", 10, 0)
        card.label:SetText(text)
        return 34
    end

    -- Twitch gets the broadcast mast, Discord the chat bubble, each in its
    -- brand colour (white line art would vanish on the light card). The
    -- two icons used to be swapped: a chat bubble next to Twitch and a code
    -- branch next to Discord.
    y = y + MakeLinkCard(y, {0.90, 0.88, 0.94, 0.40}, ICON_PATH .. "nav_broadcast",
        "|cff9146ffTwitch|r  |cff555555twitch.tv/JugoBetrugoTV|r", true, { 0.57, 0.27, 1.00 })
    y = y + MakeLinkCard(y, {0.88, 0.89, 0.94, 0.40}, ICON_PATH .. "icon_credit_discord",
        "|cff5865f2Discord|r  |cff555555discord.gg/rv2BsbE|r", true, { 0.35, 0.40, 0.95 })

    y = y + 6

    h = self:CreateSection(y, "notice", L("Notice"), true)
    y = y + h

    local betaCard = CreateFrame("Frame", nil, panel.scrollChild, "BackdropTemplate")
    betaCard:SetHeight(50)
    betaCard:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 6, -y)
    betaCard:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -6, -y)
    betaCard:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
    betaCard:SetBackdropColor(0.96, 0.94, 0.88, 0.55)
    betaCard:SetBackdropBorderColor(0.85, 0.78, 0.60, 0.30)

    betaCard.title = betaCard:CreateFontString(nil, "OVERLAY")
    SF(betaCard.title, FONT, 11, "")
    betaCard.title:SetPoint("TOPLEFT", 12, -8)
    betaCard.title:SetText("|cffffcc00BETA|r  |cffddddddThis addon is still in development|r")

    betaCard.text = betaCard:CreateFontString(nil, "OVERLAY")
    SF(betaCard.text, FONT, 10, "")
    betaCard.text:SetPoint("TOPLEFT", betaCard.title, "BOTTOMLEFT", 0, -4)
    betaCard.text:SetPoint("RIGHT", betaCard, "RIGHT", -12, 0)
    betaCard.text:SetTextColor(unpack(TEXT_SECONDARY))
    betaCard.text:SetJustifyH("LEFT")
    betaCard.text:SetText("Found a bug? Have suggestions? Report them on Discord!")

    y = y + 58

    h = self:CreateSection(y, "changelog", L("Changelog"), true)
    y = y + h

    local logCard = CreateFrame("Frame", nil, panel.scrollChild, "BackdropTemplate")
    logCard:SetHeight(520)
    logCard:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 6, -y)
    logCard:SetPoint("TOPRIGHT", panel.scrollChild, "TOPRIGHT", -6, -y)
    logCard:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8"})
    logCard:SetBackdropColor(unpack(BG_ROW))

    logCard.text = logCard:CreateFontString(nil, "OVERLAY")
    SF(logCard.text, FONT, 10, "")
    logCard.text:SetPoint("TOPLEFT", 12, -10)
    logCard.text:SetPoint("RIGHT", logCard, "RIGHT", -12, 0)
    logCard.text:SetTextColor(unpack(CHANGELOG_TEXT))
    logCard.text:SetJustifyH("LEFT")
    logCard.text:SetText(table.concat({
        "|cff66bbffv2.64.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Report what the window shows, in any mode|r\n",
        "    First section of the report menu, or /edm report party window 5.\n",
        "    Every line also shows the share of the total. Retail and Forever.\n",
        "  |cffff5555Fix|r |cffffcc00Report to chat|r\n",
        "    Reads the window whose button you pressed and the fight it shows.\n",
        "    Works on clients without the old chat function, and uses instance\n",
        "    chat in group finder groups.\n\n",
        "|cff66bbffv2.63.9|r\n",
        "  |cffff5555Fix|r |cffffcc00A fight no longer ends while the group still fights|r\n",
        "    Dead in a dungeon or raid, during a boss, in an arena match or in a\n",
        "    battleground: the fight now waits until it is really over.\n\n",
        "|cff66bbffv2.63.8|r\n",
        "  |cffff5555Fix|r |cffffcc00Dungeon and arena fights keep their final numbers|r\n",
        "    The saved fight waited only nine seconds for readable numbers and\n",
        "    could end up empty or with the next pull. Now every fight waits on\n",
        "    its own and is read through its own session. Retail and Forever.\n\n",
        "|cff66bbffv2.63.7|r\n",
        "  |cffff5555Fix|r |cffffcc00Old download site mentioned nowhere any more|r\n",
        "    Readme, changelogs and embedded libraries are cleaned up.\n",
        "    Nothing changes in how the addon works.\n\n",
        "|cff66bbffv2.63.6|r\n",
        "  |cff00cc66NEW|r |cffffcc00Updates now come from Wago Addons and GitHub|r\n",
        "    Get new versions through the Wago app\n",
        "    or addons.wago.io - search for EpicDamageMeter.\n\n",
        "|cff66bbffv2.63.5|r\n",
        "  |cffff5555Fix|r |cffffcc00Reset button: data came back until a relog|r\n",
        "    The button in the title bar only wiped our own data, not the meter of\n",
        "    the game, so the window filled up again. Forever and Retail.\n",
        "    A window on a removed fight goes back to the current one.\n\n",
        "|cff66bbffv2.63.4|r\n",
        "  |cffff5555Fix|r |cffffcc00Forever: the real cause of Waiting for combat|r\n",
        "    The spec icon is secret there during a fight and the comparison stopped\n",
        "    the whole window. Thanks for the error log!\n",
        "    One bad field now costs one row at most, never the whole window.\n\n",
        "|cff66bbffv2.63.3|r\n",
        "  |cffff5555Fix|r |cffffcc00Forever: reading the meter during a fight|r\n",
        "    Tables that only hand out secret values were taken for unreadable, so\n",
        "    the windows stayed empty until the fight ended.\n",
        "    A startup error can no longer keep the update timer from starting.\n",
        "    /edm dm shows much more: client, timer, windows, read failures, errors.\n\n",
        "|cff66bbffv2.63.2|r\n",
        "  |cffff5555Fix|r |cffffcc00Compared with the reference again|r\n",
        "    The window timer no longer reads 0:00 when the fight duration is secret.\n",
        "    Forever: first names also in combat when the GUID is secret.\n",
        "    The column legend no longer stops at a secret bar name.\n\n",
        "|cff66bbffv2.63.1|r\n",
        "  |cffff5555Fix|r |cffffcc00Forever launch check, also fixes Retail|r\n",
        "    The meter session events were never received, so a finished fight could\n",
        "    come out empty and old segments could not read their own session.\n",
        "    Opening a detail window during a fight no longer raises an error.\n",
        "    Unreadable target names are no longer stored as the fight name.\n",
        "    A mode picked in a window that was not dragged now survives a reload.\n",
        "  Forever: also ships as _Forever.toc, Remove Last Name, spec icons on old\n",
        "    fights, Retail-style debug console tabs.\n\n",
        "|cff66bbffv2.63.0|r\n",
        "  |cff00cc66NEW|r Simplified Chinese (zhCN) as an addon language, under\n",
        "    General > Addon Language. It is also used automatically on a\n",
        "    Simplified Chinese client when the language is set to Auto.\n\n",
        "|cff66bbffv2.62.2|r\n",
        "  |cff00cc66NEW|r New defaults on a first install: bar height 22, light text,\n",
        "    class-coloured names, glass window, dark tooltip with an orange frame.\n",
        "    English is now the default language - pick another one under General.\n",
        "    Existing profiles keep what they have saved.\n\n",
        "|cff66bbffv2.62.1|r\n",
        "  |cff00cc66FIX|r Errors from a Retail log: a secret GUID compared in the tooltip,\n",
        "    invalid colour values in the tooltip and the bar flash; the diagnosis\n",
        "    no longer reports the missing combat log on Retail as an error.\n\n",
        "|cff66bbffv2.62.0|r\n",
        "  |cff00cc66NEW|r Profiles: import / export. Export the current profile as text\n",
        "    and read it back in (into the current or a new profile).\n",
        "    The text is checked and never run as code.\n\n",
        "|cff66bbffv2.61.0|r\n",
        "  |cff00cc66NEW|r Artwork pack 5: channel pictures and language in the report menu,\n",
        "    damage schools in the analysis window, death/pull/kill markers in the\n",
        "    graph, a frame for debuffs in Tank Watch, a logo in the setup wizard.\n\n",
        "|cff66bbffv2.60.0|r\n",
        "  |cff00cc66NEW|r Artwork pack 4: icons and status glyphs in the tools, empty-state\n",
        "    pictures, title banners in the Boss Report and the Arena Summary\n",
        "    (victory, defeat, draw).\n\n",
        "|cff66bbffv2.59.1|r\n",
        "  |cff00cc66FIX|r Analysis window: the chip rows adapt to the window width\n",
        "    (nothing outside the frame any more); segment chips show the fight\n",
        "    length separately so equal names stay distinguishable.\n\n",
        "|cff66bbffv2.59.0|r\n",
        "  |cff00cc66FIX|r Tracker and detail windows checked (all modes, segments, skins,\n",
        "    Retail/Classic): the Team/Enemy switch and the spell tooltip now follow\n",
        "    the language; \"0 hits\" for missing data is gone.\n\n",
        "|cff66bbffv2.58.0|r\n",
        "  |cff00cc66NEW|r More tools (Settings, tab \"Tools\"): Spell Compare (/edm compare),\n",
        "    Tank Watch (/edm tank), Boss Report (/edm boss), Boss History\n",
        "    (/edm history) and Threat Strip (/edm threat).\n\n",
        "|cff66bbffv2.57.0|r\n",
        "  |cff00cc66NEW|r Tools: Group Check (/edm check) shows item level, repair,\n",
        "    food and flasks of the group, on Retail also the Mythic+ rating, and\n",
        "    reports missing consumables with one click.\n",
        "    New tab \"Tools\" in the settings.\n\n",
        "|cff66bbffv2.56.0|r\n",
        "  |cff00cc66FIX|r Analysis window in combat (Retail): now shows players, spells\n",
        "    and targets of the running fight instead of staying empty. \"Overall\"\n",
        "    shows all fights instead of only the last one. Tooltip: the percent\n",
        "    column and long spell names are no longer cut off.\n\n",
        "|cff66bbffv2.55.0|r\n",
        "  |cff00cc66FIX|r Settings checked: switches that did nothing - \"Suppress alerts\"\n",
        "    and \"60 updates per second\" - now work. Four dead switches in the\n",
        "    Broadcaster tab (Mythic+, cache, help tips) and the empty tab\n",
        "    \"Mythic Dungeon\" are removed.\n\n",
        "|cff66bbffv2.54.0|r\n",
        "  |cff00cc66NEW|r Epic: more artwork in the meter window\n",
        "    Scroll indicator for the row list (groove and handle, only when the\n",
        "    list is longer than the window). Mode and segment pickers as cards,\n",
        "    the active one with a glowing edge, a golden shimmer under the mouse.\n",
        "    A stripe behind the column header, the size grip as artwork.\n\n",
        "|cff66bbffv2.53.0|r\n",
        "  |cff00cc66NEW|r Minimap button with its own ring (gold, orange on hover) around\n",
        "    the logo. Empty state with a picture under Epic; a past segment\n",
        "    without data shows \"No data\" instead of \"Waiting for combat\".\n",
        "    Chips in the toolbar with a matching icon: segment (Overall, current,\n",
        "    boss, trash, dungeon, raid, arena, battleground) and team or enemy.\n\n",
        "|cff66bbffv2.52.0|r\n",
        "  |cffff5555Fix|r Appearance: settings that did nothing\n",
        "    \"My bar first\" was read by nothing - now it works.\n",
        "    Dead under the glass frame (default): zebra stripes, class colour\n",
        "    as background, glow on hover, highlight colour, bar overlay,\n",
        "    background and border. The first four now act on track and card,\n",
        "    the others show a note.\n",
        "    \"Rank colours\" only worked with class colour off; now it colours\n",
        "    the first three bars. Icon size also applies under Epic.\n",
        "    After picking a skin the sliders show the new values.\n\n",
        "|cff66bbffv2.51.1|r\n",
        "  |cffff5555Fix|r Switches in the settings under Epic: the second switch of every\n",
        "    double row and all single switches showed the old blue and a white\n",
        "    block under the new artwork. The old parts are now removed for\n",
        "    good instead of just made transparent.\n\n",
        "|cff66bbffv2.51.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00New default font: Liberation Sans Bold|r\n",
        "    Looks like Arial Bold (same metrics), may be bundled freely\n",
        "    and supports Cyrillic. Applies to bars, title, footer,\n",
        "    tooltip and the fixed texts of the addon. A font you chose yourself\n",
        "    stays. Takes effect only after a complete restart of WoW.\n\n",
        "|cff66bbffv2.50.2|r\n",
        "  Epic is now the default skin everywhere: new and reset profiles get\n",
        "    Epic in full, unknown skin names fall back to Epic, the skin picker\n",
        "    and the wizard start on Epic. A skin you chose yourself stays.\n\n",
        "|cff66bbffv2.50.1|r\n",
        "  |cffff5555Fix|r Epic: the chips in the toolbar (mode, team, segment) did not\n",
        "    follow the font setting. They now take the font and style of the\n",
        "    bars, two points smaller.\n\n",
        "|cff66bbffv2.50.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00One brand: colours and wordmark from the logo|r\n",
        "    One wordmark and one palette (flame orange, gold, silver, navy)\n",
        "    everywhere: title, settings, minimap tooltip, wizard, ESC menu.\n",
        "    The Epic accent is now flame orange instead of cyan, in the artwork\n",
        "    too (selection, switches, navigation, tabs, banners).\n",
        "    Title buttons glow gold uniformly, Close stays red.\n\n",
        "|cff66bbffv2.49.0|r\n",
        "  |cffff5555Fix|r Epic: rows always stayed in the narrow layout (bar behind\n",
        "    name and numbers), even in a wide window. The width only came through\n",
        "    the size event, which never fires for rows that are already built.\n",
        "  |cff00cc66NEW|r Spell tooltip and breakdown in the draft style: a narrow\n",
        "    groove with the share instead of a bar across the whole row, fine\n",
        "    divider lines, player and segment chips as cards.\n\n",
        "|cff66bbffv2.48.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Epic follows the draft now, not just its colours|r\n",
        "    Rows as cards: rank in a ring (place 1 amber), class icon in a ring\n",
        "    in class colour, name, narrow bar in its own groove, numbers on the\n",
        "    right. In a narrow window the bar runs behind name and numbers.\n",
        "    Toolbar with three chips: mode with icon (edge in the mode colour),\n",
        "    team/enemy, segment with a clock, each with an arrow.\n",
        "    Title buttons as visible frames with white icons.\n",
        "    Epic rows a bit taller (22) with font 12; if you have been on\n",
        "    Epic since 2.47.0 the skin is applied once more.\n\n",
        "|cff66bbffv2.47.1|r\n",
        "  |cffff5555Fix|r The switches in the settings were empty boxes under Epic. The\n",
        "    helper for their artwork sat in the code above a function that\n",
        "    calls it and therefore aborted midway. The artwork is now set\n",
        "    first; the check before every version finds this kind of error\n",
        "    from now on.\n\n",
        "|cff66bbffv2.47.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00New default look \"Epic\" built from real artwork|r\n",
        "    So far the addon drew almost everything itself. Epic assembles\n",
        "    finished artwork: graphite surfaces, cyan accents, amber for place 1.\n",
        "    Meter window: surface, title bar, footer, mode chip in the\n",
        "    mode colour, framed title buttons.\n",
        "    Player rows: recessed track, glow under the mouse and on your own\n",
        "    row, ring around the class icon, rank plates.\n",
        "    Menus, tooltips, detail windows, breakdown and graph as panels.\n",
        "    Settings (dark themes): sections, switches, sliders, dropdowns,\n",
        "    cards, navigation, buttons, scroll bar.\n",
        "    If you had Nova, Modern or no skin you get Epic once; a skin you\n",
        "    chose yourself stays. All other skins remain available.\n",
        "  |cff00cc66NEW|r New logo, new artwork for all 20 bar textures and\n",
        "    the last nine icons in the old colourful style.\n",
        "  Detail window: the active tab tints its icon in its accent colour.\n",
        "  |cffff5555Fix|r Credits: Twitch and Discord had swapped icons.\n\n",
        "|cff66bbffv2.46.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Decimal places|r (Appearance, bar content): 0, 1 or 2\n",
        "    for all shortened numbers, in combat and after. Default 1.\n",
        "  |cffff5555Fix|r In combat the numbers on the bars ran to many decimal\n",
        "    places. What the client does not let us read went to its own\n",
        "    shortening without any settings. Like in the reference it now gets\n",
        "    a configuration - bars, footer and tooltips.\n\n",
        "|cff66bbffv2.45.2|r\n",
        "  |cffffcc00Faster on Retail and Forever|r\n",
        "    The query \"is the server in combat\" ran without a pause, once per\n",
        "    frame, and rebuilt the complete session table each time. Now it runs\n",
        "    twice per second. Several windows with the same session fetch it\n",
        "    only once per frame.\n",
        "  |cffffcc00Classic clients|r Hidden windows are no longer redrawn, a window\n",
        "    with an error no longer stops the others, and the bars no longer\n",
        "    build a tooltip cache that only the Blizzard meter API needs.\n",
        "  |cffff5555Fix|r The DPS number in brackets and the share stayed put when a\n",
        "    player stopped doing anything while their own value stayed equal.\n",
        "    Both now count towards the change check.\n",
        "  Less garbage in the combat log handler: damage-taken and resource\n",
        "    counters without a closure per event.\n\n",
        "|cff66bbffv2.45.1|r\n",
        "  |cffff5555Fix|r |cffffcc00Overall view and loss of control (Classic clients)|r\n",
        "    Overall: damage taken, avoidable damage and healing received stayed\n",
        "    empty for players because only the current fight was counted. Now they\n",
        "    land in both segments, with sources and spell breakdown.\n",
        "    CC breaks were never counted: the event was caught earlier as a\n",
        "    normal aura. Now it reaches the right branch.\n",
        "  Faster: events nobody evaluates are discarded before the group check\n",
        "    runs; a player's class is no longer looked up on every hit.\n",
        "  Error log: errors in the graph and the detail window now land in\n",
        "    /edm diag instead of being swallowed silently.\n\n",
        "|cff66bbffv2.45.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Alignment with the reference as of October|r\n",
        "  |cffff5555Fix|r Names on WoW Forever showed the realm (\"Lgb Tqp\" instead of\n",
        "    \"Lgb\"): there \"Name Realm\" comes with a space. Now every name goes\n",
        "    through one shared function with the GUID, like in the reference -\n",
        "    bars, tooltip, detail window, breakdown and chat report.\n",
        "  |cff00cc66NEW|r Remove realm names (Appearance, under nicknames), on by default\n",
        "  |cff00cc66NEW|r Percent type: relative to the total (default) or to the best\n",
        "    player (Appearance, bar content)\n",
        "  |cff00cc66NEW|r Shown buttons: every title bar button can be switched off on\n",
        "    its own (Window); the bar closes up\n",
        "  Hardened: secret tables are no longer counted or indexed,\n",
        "    a secret duration in the chat report counts as none\n\n",
        "|cff66bbffv2.44.3|r\n",
        "  |cffff5555Fix|r |cffffcc00Retail patch 12.1.5 and two errors from the error log|r\n",
        "    Retail is on 12.1.5 (interface 120105), the manifest only named\n",
        "    12.1.0 - the client listed the addon as out of date. Now both are\n",
        "    in (120100 and 120105). Nothing changes on the data path, the\n",
        "    Blizzard meter API is the same.\n",
        "    ESC menu button: could anchor to itself in a circle (\"Cannot anchor\n",
        "    to a region dependent on it\") and at times existed twice. Now it is\n",
        "    created once, never below a button that hangs on it, with a\n",
        "    fallback spot at the menu edge.\n",
        "    The addon icon in the addon list was empty (file missing) -\n",
        "    now the app icon.\n\n",
        "|cff66bbffv2.44.2|r\n",
        "  |cffff5555Fix|r |cffffcc00Hiding the title bar|r\n",
        "    The switch \"Show title bar\" (Window, title bar) did not really do what\n",
        "    it should: every skin choice switched the bar back on - the one-time\n",
        "    switch to Nova in 2.40.0 as well - and when hidden an empty strip\n",
        "    stayed at the top. Skins now leave the choice alone (the status bar\n",
        "    too), and the toolbar moves up. Without a title bar: right-click in\n",
        "    the window opens the settings, right-click on a bar the menu.\n\n",
        "|cff66bbffv2.44.1|r\n",
        "  |cffff5555Fix|r |cffffcc00The sun/moon button threw the new design away|r\n",
        "    The new shapes hung on the theme \"Nova\" - Light, Arena and\n",
        "    Dark fell back to the old square elements, with leftovers of the\n",
        "    previous look. Now glass, pill switches, round buttons and cards\n",
        "    apply in all four themes; the button only changes the colours.\n",
        "    In the light theme dark tints and a dark wordmark.\n",
        "    Turn it off only via \"Rounded glass frame\" (applies to meter and\n",
        "    settings together).\n\n",
        "|cff66bbffv2.44.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Settings and graph redesigned|r\n",
        "    New default theme \"Nova\": round glass surface with a shadow,\n",
        "    pill switches with a round knob, round sliders, round colour swatches,\n",
        "    rounded dropdowns with a glass menu, sections as cards,\n",
        "    slim scroll bar. Nothing changes in function - every setting works\n",
        "    as before. The theme button switches between Nova, Light, Arena and\n",
        "    Dark; a theme you chose yourself stays.\n",
        "    Graph: open chart on glass instead of a box, coral/mint,\n",
        "    round points, glass hover card, text without a hard outline.\n\n",
        "|cff66bbffv2.43.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Own icon set and app icon|r\n",
        "    A consistent set of clear line icons, tinted in game:\n",
        "    title bar (including Close instead of \"x\"), all 36 entries in the\n",
        "    mode menu in category colour instead of borrowed spell icons,\n",
        "    settings sidebar, Reset / Reload, group lock.\n",
        "    New app icon (glass squircle with rising bars) in the title bar,\n",
        "    settings, wizard and as the minimap button.\n",
        "  |cffff5555Fix|r The note \"no data yet\" showed an empty box\n\n",
        "|cff66bbffv2.42.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Glass frame for all skins|r\n",
        "    Every skin is now drawn in the round glass frame and brings\n",
        "    its own colours: window and border colour, accent colour for\n",
        "    lines, logo, bar track and popups, plus its bar texture -\n",
        "    which now reaches into the round ends. Square bar effects\n",
        "    of the skins rest meanwhile. The switch \"Rounded glass frame\" under\n",
        "    Appearance brings the flat frames back.\n",
        "  |cff00cc66NEW|r Rank plates: gold, silver, bronze for the top 3\n",
        "  |cff00cc66NEW|r Title icons rest grey, colour only on hover\n",
        "  |cffff5555Fix|r Footer showed an empty box instead of a clock\n",
        "  |cffff5555Fix|r Column header \"Player\" was not translated in any language\n\n",
        "|cff66bbffv2.41.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Nova everywhere|r\n",
        "    Everything that opens from the meter now has the same look:\n",
        "    spell tooltip, mode and segment menu, report menu,\n",
        "    breakdown, statistics window with spell detail, and graph.\n",
        "    Round glass surface, soft shadow, fine light edge. Square\n",
        "    title strips and lines at the top edge disappear under Nova,\n",
        "    texts, icons and buttons stay. Every window keeps its own\n",
        "    colour; with another skin the old frame comes back.\n\n",
        "|cff66bbffv2.40.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Nova - the new default design|r\n",
        "    The window is now dark glass with round corners, a fine\n",
        "    light edge on top and a soft shadow.\n",
        "    Bars are pills: a subtle track, the class colour on it,\n",
        "    both ends round, with a soft gloss. Your own track is brighter.\n",
        "    Icons are round and sit to the left of the pill.\n",
        "    The toolbar is a segment switch: the active mode is a chip in\n",
        "    the mode colour (damage orange, healing green, the rest violet).\n",
        "    Title and footer are thin, fading lines, the logo is round.\n",
        "    More air between the rows, nothing touches the edge any more.\n",
        "    If you had \"Modern\" or no skin you get Nova once;\n",
        "    a skin you chose yourself stays. All skins remain under\n",
        "    Settings - Appearance, Nova now comes first there.\n\n",
        "|cff66bbffv2.39.4|r\n",
        "  |cffff5555Fix|r |cffffcc00Mode menu on WoW Forever|r\n",
        "    The menu asked \"is this Retail?\" instead of \"is there a\n",
        "    combat log?\". Forever is neither and so got fifteen additional\n",
        "    modes that can never have data, a whole resources column - and\n",
        "    CC breaks and resurrections sat on the same rows as threat and\n",
        "    spells, on top of each other. Forever now has the same menu as Retail.\n",
        "    The switch \"Merge pets\" also disappears there, which the\n",
        "    addon switches back on at every login anyway.\n",
        "    The info page still showed \"v2.4.0\" - now the real version.\n\n",
        "|cff66bbffv2.39.3|r\n",
        "  |cffff5555Fix|r |cffffcc00Five errors found in a review|r\n",
        "    |cffffcc00Name comparison could kill the window|r - three places\n",
        "    compared an actor name with a double equals sign.\n",
        "    In combat this name is a protected value, and a\n",
        "    comparison with it does not return false but throws - all\n",
        "    three sit in the bars' drawing path, where a throw takes the whole\n",
        "    window with it for the rest of the fight. The same error the\n",
        "    tooltip once died of. Now a shared comparison checks readability\n",
        "    first.\n",
        "    |cffffcc00Snapped windows were never saved|r - 2.37.5\n",
        "    demands that a window is marked as placed by the user. Dragging and\n",
        "    resizing set the mark, snapping did not - the new position was\n",
        "    rejected on leaving.\n",
        "    |cffffcc00The delayed start could wait forever|r - 2.38.2 waits\n",
        "    for its own ADDON_LOADED. If the start is triggered from exactly\n",
        "    that event, it is already past and never comes again. Now\n",
        "    PLAYER_LOGIN counts too, and after one second it starts anyway.\n\n",
        "|cff66bbffv2.39.2|r\n",
        "  |cffff5555Fix|r |cffffcc00Settings storage now uses AceDB|r - the\n",
        "    other half of the position problem, and it was home-made.\n",
        "    There are two cores. The Classic core stores with AceDB -\n",
        "    one line, the same library every addon uses. The\n",
        "    Retail core rebuilt the same structure by hand and read the\n",
        "    global table at a moment that is not guaranteed.\n",
        "    This never showed because the client the Retail core was\n",
        "    written for provides it in time. With 2.37.0 Forever moved\n",
        "    to this core - rightly, because it has no combat log - and\n",
        "    inherited the storage with it. Up to 2.36.x it ran through the\n",
        "    Classic core and remembered the position without problems.\n",
        "    The Retail core now uses AceDB too. The format on disk is\n",
        "    identical, existing settings are taken over instead of reset.\n",
        "    Switching profiles also runs through AceDB now.\n\n",
        "|cff66bbffv2.39.1|r\n",
        "  |cffff5555Fix|r |cffffcc00The client managed the window position, not|r\n",
        "    |cffffcc00the addon|r - two systems held a position for the same\n",
        "    window, and the client's won. Its layout file said\n",
        "    BOTTOMRIGHT -321/140, our saved variables BOTTOMRIGHT -405.8/78.3.\n",
        "    A frame the client regards as placed by the user ends up in that\n",
        "    file and is set from it on load - after the addon has set its\n",
        "    position. So it was remembered and overruled.\n",
        "    The window is now taken out of the client's layout management.\n",
        "    That is exactly how the reference does it for all of its windows.\n",
        "  |cffff9d2eCorrection|r |cffffcc00to 2.39.0|r - it said the Forever beta never\n",
        "    reads saved variables back. That was wrong. The counter-proof\n",
        "    lay on the same disk: Questie's file there is 7.6 MB and consists\n",
        "    of data it learns while playing. That can only grow if it is read back.\n\n",
        "|cff66bbffv2.39.0|r\n",
        "  |cffff9d2eFound|r |cffffcc00The Forever beta never reads settings|r\n",
        "    |cffffcc00back|r - it is not the addon's fault, and no version\n",
        "    could have fixed it. The proof is in a foreign addon:\n",
        "    BugGrabber counts up every login. On Forever the counter\n",
        "    is at 1, on Classic Era at 4, on Anniversary at 53. A counter that only\n",
        "    rises can only be at 1 if the old value is never read.\n",
        "    The client writes on logout - the file is 7.6 KB\n",
        "    and holds a real window position - and does not read it\n",
        "    on login.\n",
        "  |cff00cc66NEW|r |cffffcc00UserConfig.lua|r - addon files are read on every\n",
        "    start. The window position can be pinned there\n",
        "    and beats the saved variables. The file ships empty\n",
        "    and does nothing as long as nothing is in it.\n",
        "  |cff00cc66NEW|r |cffffcc00/edm savepos|r - prints position and size as a\n",
        "    ready block to copy in there.\n\n",
        "|cff66bbffv2.38.3|r\n",
        "  |cff8899aaSearch|r |cffffcc00Window still lands in the middle|r - two of\n",
        "    three parts are confirmed fine: the save file holds a real\n",
        "    dragged position, so saving is right. And the wizard stays away,\n",
        "    so the database is loaded correctly.\n",
        "    Two possibilities remain that must be told apart: either\n",
        "    the restore still finds nothing, or it finds the position,\n",
        "    sets it, and something moves the frame afterwards.\n",
        "    The diagnosis now prints one line per window: what was\n",
        "    read and where the frame really is.\n\n",
        "|cff66bbffv2.38.2|r\n",
        "  |cffff5555Fix|r |cffffcc00Nothing was ever remembered|r - the measurement\n",
        "    from 2.38.1 answered it at the first attempt: SV present\n",
        "    at init: NO.\n",
        "    The database was built before the client attached the saved\n",
        "    variables. As nothing was there, an empty table was put in as the\n",
        "    global - and from then on that was the addon's entire\n",
        "    memory. On logout the file was overwritten with it, so it held\n",
        "    exactly one session.\n",
        "    That is where all the symptoms came from: the window in the middle,\n",
        "    the setup wizard that kept coming back, and a file that never\n",
        "    held more than one session.\n",
        "    The database is no longer built at that point. If the\n",
        "    variables are not there yet, the addon waits for its own\n",
        "    ADDON_LOADED - then they always are - and only then starts.\n",
        "    On clients that provide them in time this branch never runs;\n",
        "    that is why it never happened there.\n\n",
        "|cff66bbffv2.38.1|r\n",
        "  |cff8899aaSearch|r |cffffcc00Settings that reset every session|r\n",
        "    - two diagnoses in a row told it: the first reported a saved\n",
        "    window position, the second none. The file on disk held a real,\n",
        "    self-dragged position meanwhile. So writing works,\n",
        "    nothing is read on login.\n",
        "    There is exactly one explanation: the database is built from\n",
        "    a global table. If it is not there yet when building, an empty one\n",
        "    is put in its place - and on logout the file is overwritten with it.\n",
        "    This version does not assume that, it measures it: the diagnosis\n",
        "    has a line SV present at init. Plus a guard that adopts the\n",
        "    real table if it is attached later, merging what happened\n",
        "    in between instead of throwing it away.\n\n",
        "|cff66bbffv2.38.0|r\n",
        "  |cffff5555Fix|r |cffffcc00Window position and setup wizard|r - both\n",
        "    had the same cause. The diagnosis pinned it down:\n",
        "    it reported the geometry as present and in the same breath\n",
        "    the window as placed by default. The same read access that\n",
        "    finds nothing when the windows are built finds the data\n",
        "    seconds later - the database is simply not reliably up at that moment.\n",
        "    For the wizard it was worse: its check ran one frame after loading\n",
        "    and counted missing storage as never set up. So answer no, just\n",
        "    because the answer was not loaded yet.\n",
        "    Now both wait for a real answer: the geometry is set a second\n",
        "    time as soon as the database is safely up, and the wizard knows\n",
        "    three answers instead of two - show, do not show, or not decidable\n",
        "    yet. Only the first two act, the third tries again.\n\n",
        "|cff66bbffv2.37.5|r\n",
        "  |cffff5555Fix|r |cffffcc00The default position overwrote the saved one|r\n",
        "    - the save file gave it away: the position was point CENTER,\n",
        "    x 0, y -0. That -0 can only come from the default branch in the\n",
        "    addon, so what was stored was never a position you chose but the\n",
        "    addon's default, written back over the real one.\n",
        "    A circle: if a restore fails once, the window is centred, and the\n",
        "    next save writes that centre over the entry it could not read.\n",
        "    A save is now refused if it would write an untouched default over\n",
        "    a saved position. Only dragging or resizing makes a window\n",
        "    overwritable. The diagnosis shows how many windows came from\n",
        "    storage and how many were placed by default.\n\n",
        "|cff66bbffv2.37.4|r\n",
        "  |cffff5555Fix|r |cffffcc00Window position had only one source|r - on moving, the\n",
        "    geometry is written to two stores: one per character and one in the\n",
        "    profile. The size read both, the position only the first. If that\n",
        "    came back empty the window landed in the middle although the profile\n",
        "    still knew the spot. The position now reads both as well.\n",
        "  |cff00cc66NEW|r |cffffcc00The diagnosis says whether anything was loaded at all|r\n",
        "    - a stamp is stored on logout and read on login. /edm diag shows\n",
        "    whether it came back and how many window positions are saved. If the\n",
        "    stamp is missing after a logout, nothing the addon wrote survived -\n",
        "    then it is the client and no change to the window code would help.\n\n",
        "|cff66bbffv2.37.3|r\n",
        "  |cffff5555Fix|r |cffffcc00Window jumped to the middle after every reload|r\n",
        "    - position and size were only saved when you released the frame\n",
        "    after dragging or used the resize grip. Never otherwise.\n",
        "    Every other way of moving or scaling a window was lost on reload:\n",
        "    snapping to another window, the size and scale sliders, a profile\n",
        "    switch, or simply a window you had not touched this session.\n",
        "    Both cores now write the geometry when the game writes the saved\n",
        "    variables on exit. That covers every case, because it does not\n",
        "    matter how the window got there - only where it stands.\n\n",
        "|cff66bbffv2.37.2|r\n",
        "  |cffff5555Fix|r |cffffcc00No spell data although it was there|r - the tooltip\n",
        "    reported no spell data on Forever while the breakdown of the same\n",
        "    player listed it with numbers. 2.37.0 detached the choice of data\n",
        "    source from the version number but left all other places alone.\n",
        "    Sixteen of them asked the wrong question: not a Retail feature,\n",
        "    but whether reading from Blizzard's meter API is allowed. On\n",
        "    Forever the answer was no - so no spells in the tooltip, empty\n",
        "    target lists and two missing display modes.\n",
        "    All sixteen now ask for the data source. On the clients that\n",
        "    already worked this changes nothing. Three places stay on purpose:\n",
        "    the specialisation icon (the API is missing on Forever, the class\n",
        "    icon is right there), the parser gates and the graph look.\n\n",
        "|cff66bbffv2.37.1|r\n",
        "  |cffff5555Fix|r |cffffcc00Small numbers with all decimal places|r - below a\n",
        "    thousand numbers were rounded to whole ones, so 4.52 DPS became 5 -\n",
        "    and where a value reached a text field without the formatter it\n",
        "    stood in full precision: 4.5234234.\n",
        "    Small numbers now keep exactly one decimal: 4.5234234 becomes 4.5,\n",
        "    and 0.4 stays 0.4 instead of turning into 0. Whole numbers keep no\n",
        "    decimal, so 12 does not become 12.0, and the abbreviated ranges\n",
        "    stay unchanged - 1234 is still 1.2K.\n",
        "    Also rounded: the diagnosis printed the segment length raw, as\n",
        "    dur=9.8100000000013. Now dur=9.8.\n\n",
        "|cff66bbffv2.37.0|r\n",
        "  |cffff5555Fix|r |cffffcc00No numbers on Forever|r - fights were detected, the\n",
        "    duration was right, segments were saved - and every damage value\n",
        "    stayed zero.\n",
        "    Forever is a 1.x client, so it ran on the combat log path like Era,\n",
        "    TBC, Wrath and Mists. But it uses the modern engine, and that has no\n",
        "    read function for the combat log. The parser reads every event\n",
        "    through exactly that function in a protected call - which returned\n",
        "    false, and every event was discarded one line later without a\n",
        "    single error.\n",
        "    The data source is now decided by what the client can do, not by\n",
        "    the version number: if the log is not readable and the meter API is\n",
        "    there, the meter API is used. Nothing changes on the five clients\n",
        "    that already worked.\n",
        "    Forever thereby uses the same path as Retail - and inherits its\n",
        "    limit: hit details such as max hit and crits come from the log and\n",
        "    are missing there.\n\n",
        "|cff66bbffv2.36.6|r\n",
        "  |cff00cc66NEW|r |cffffcc00/edm diag now says why nothing is recorded|r\n",
        "    - so far every module could be green and the meter still empty.\n",
        "    The reason: the parser reads every combat log event through a\n",
        "    protected call. If the read function is missing it simply returns\n",
        "    false and the event is dropped silently one line later.\n",
        "    Four new lines, all readable outside combat too: whether the read\n",
        "    function exists at all, how many events fired and how many were\n",
        "    readable, which functions C_DamageMeter really has here, and which\n",
        "    of the two paths the addon uses right now.\n",
        "    Important for Forever: it is a 1.x client on the modern engine, and\n",
        "    the version number says nothing about whether the log is open to\n",
        "    addons.\n\n",
        "|cff66bbffv2.36.5|r\n",
        "  |cffff5555Fix|r |cffffcc00/edm dm said Unknown command|r - this diagnosis only\n",
        "    existed in the Retail half of the addon because it reports on\n",
        "    Blizzard's meter API, which no client of the Classic family has. On\n",
        "    Era, TBC, Wrath, Mists and Forever you got Unknown command. Now it\n",
        "    says it only works on Retail.\n",
        "  |cffff5555Fix|r |cffffcc00Fight duration with thirteen decimals|r - the debug line\n",
        "    at the end of a fight printed the raw number, a six-second fight\n",
        "    showed as 6.2139999999999. Now two places.\n\n",
        "|cff66bbffv2.36.4|r\n",
        "  |cffff5555Fix|r |cffffcc00A second knock-off was forced on all addons|r\n",
        "    - the bundled data library was a 72-line knock-off instead of the\n",
        "    90-line original - and reported the same version number. The game\n",
        "    keeps only one copy per name, the one loaded first. This addon\n",
        "    loads early, so on every machine where another addon brings the\n",
        "    same library everything ran through our knock-off.\n",
        "    The two are not interchangeable: the knock-off put its state in\n",
        "    public fields, the original in local ones, and has extra functions.\n",
        "    The real LibDataBroker-1.1 is bundled now.\n",
        "    The second case of its kind in two versions. This time all shared\n",
        "    libraries were compared byte for byte instead of only the version\n",
        "    numbers - a knock-off can carry the same number. Result: everything\n",
        "    else is genuine.\n\n",
        "|cff66bbffv2.36.3|r\n",
        "  |cffffaa00Tweak|r |cffffcc00Real minimap library|r - the last two versions each\n",
        "    fixed one symptom of the same cause, this one removes the cause.\n",
        "    The addon shipped a shortened knock-off of LibDBIcon, 197 lines\n",
        "    against 584 in the original, under the same library name. The game\n",
        "    keeps only one copy per name - if another addon brought the\n",
        "    original, two different implementations shared one table.\n",
        "    The real LibDBIcon-1.0 version 55 is bundled now, byte for byte\n",
        "    like in other addons. Two identical copies cannot contradict each\n",
        "    other. The other libraries were checked too and are genuine - the\n",
        "    minimap was the only knock-off.\n\n",
        "|cff66bbffv2.36.2|r\n",
        "  |cffff5555Fix|r |cffffcc00Minimap button, second cause|r - 2.36.1 repaired the\n",
        "    registration, after that the callback ran into the next problem:\n",
        "    the table lacked the required field. Another addon ships a\n",
        "    different build of the same library, and the game gives all builds\n",
        "    the same table. The second one only initialises the fields it\n",
        "    knows - a field that only our build uses can already be gone.\n",
        "    That was exactly the case. The two places that use this field now\n",
        "    create it again instead of relying on it.\n\n",
        "|cff66bbffv2.36.1|r\n",
        "  |cffff5555Fix|r |cffffcc00Minimap button error on Forever|r - the library registered\n",
        "    its callback on the wrong object. CallbackHandler puts\n",
        "    RegisterCallback on the library itself and returns a registry that\n",
        "    can only fire events - so the call there went nowhere. It only\n",
        "    happened with a certain load order, which is why it stayed\n",
        "    unnoticed for a long time.\n",
        "  |cff8899aaNote|r |cffffcc00Foreign errors with our path|r - the addon ships the\n",
        "    Ace3 libraries, and the game keeps only one copy per library. If\n",
        "    ours loads first, all other addons use it - and their errors then\n",
        "    show our file paths although nothing of ours is involved. If the\n",
        "    trace ends in another addon's file or in a game function that no\n",
        "    longer exists on the client, the error is there.\n\n",
        "|cff66bbffv2.36.0|r\n",
        "  |cff55ff55New|r |cffffcc00Runs on Forever (Classic+), patch 1.60.1|r\n",
        "    - seventh client. The addon now ships a file the Forever loader\n",
        "    reads, and no longer counts as out of date there.\n",
        "    It is called EpicDamageMeter_Camelot.toc - Camelot, not Forever:\n",
        "    that is the suffix the loader really looks for, just as Classic Era\n",
        "    looks for _Vanilla. A wrongly named suffix is not an error, it is\n",
        "    simply ignored - the worst outcome, because nothing points to it.\n",
        "    Almost nothing had to change in the code: 1.60.1 lies in the range\n",
        "    the addon already treats as a 1.x client. That is why the numbers\n",
        "    are complete there instead of limited like on Retail - 1.x still\n",
        "    has a combat log, so also hits, crits, averages and max hits.\n",
        "    Only the naming was wrong: the two places that report the client\n",
        "    would have called Forever \"Classic Era\". Now it says Forever\n",
        "    (Classic+), which helps with error reports.\n\n",
        "|cff66bbffv2.35.3|r\n",
        "  |cffff5555Fix|r |cffffcc00Flood of warnings from the error catcher|r - one message\n",
        "    came 1743 times. Of all things the part that collects errors for\n",
        "    the debug console produced it itself.\n",
        "    It sees every error in the game and has to read the text to decide\n",
        "    whether it is ours. On 12.x such a text is often protected, and\n",
        "    every read throws - so every foreign error became a warning from\n",
        "    us. Unreadable texts are now replaced by a placeholder at once;\n",
        "    own errors are still recognised by the stack.\n",
        "  |cffffaa00Tweak|r |cffffcc00Clearer message for missing hit details|r\n",
        "    - instead of just \"not measurable\" it now says what is missing\n",
        "    (max hit, hits, crits) and why: addons have had no combat log\n",
        "    since 12.0. On Classic, TBC, Mists and Wrath these values are\n",
        "    still there.\n\n",
        "|cff66bbffv2.35.2|r\n",
        "  |cffff5555Fix|r |cffffcc00Error flood with the segment menu open|r - the menu threw\n",
        "    an error in every single frame while it was open. That is why the\n",
        "    messages came in bursts of eighteen and more.\n",
        "    The menu closes on a click outside, and the check for that used a\n",
        "    global helper function that no longer exists on the client. The\n",
        "    three other menus in the addon use the frame's own method for it\n",
        "    and never had the problem. This one was simply written\n",
        "    differently; now it matches the others.\n\n",
        "|cff66bbffv2.35.1|r\n",
        "  |cffff5555Fix|r |cffffcc00Three errors around the bar icon|r\n",
        "    Turning the icon off left a hole instead of space. The texture was\n",
        "    hidden but kept its full width - and rank and name hang on its\n",
        "    right edge. Every row stayed indented by an icon that was not\n",
        "    there. Now it shrinks to a point, as the shape None always did.\n",
        "    The round shape draws a ring, which is a texture of its own that\n",
        "    does not follow the icon. Whoever switched from Round to None or\n",
        "    turned the icon off with the round shape kept a ring that framed\n",
        "    nothing. It now disappears with the icon.\n",
        "    With icons on - the default - nothing changes.\n\n",
        "|cff66bbffv2.35.0|r\n",
        "  |cffffaa00Look|r |cffffcc00Calmer settings window|r - four changes in the same\n",
        "    direction: less that fights for attention.\n",
        "    One accent colour instead of three. Blue for heads and buttons,\n",
        "    salmon for sliders and values, green for switches - three equally\n",
        "    loud signal colours, none led. Sliders and values now use the\n",
        "    accent colour, green means only one thing: this switch is on.\n",
        "    Section heads no longer shout. Each had a background, gradient,\n",
        "    border and three accent stripes that together drew a bright box\n",
        "    around the label. The marker on the left stays; the outline of the\n",
        "    text is gone. The Arena design keeps the box - that is what it is for.\n",
        "    Colour swatches are finally visible. A nearly black colour on a\n",
        "    nearly black ground showed nothing. Now a light plate sits behind\n",
        "    it, plus a visible border.\n",
        "    The line under the title is a subtitle again instead of a banner.\n",
        "    Nothing was moved or removed.\n\n",
        "|cff66bbffv2.34.2|r\n",
        "  |cffff5555Fix|r |cffffcc00Broken sentence on an empty report|r - whoever reported\n",
        "    an empty segment got a sentence glued together from three parts:\n",
        "    |cffaaaaaaNo damage data to report|r in the wrong word order.\n",
        "    Three errors in one line. First a duplicate language key: there\n",
        "    were two translations for |cffaaaaaaNo|r, and Lua keeps only the\n",
        "    last one and drops the first silently - the yes/no answer won.\n",
        "    Five of six languages affected. Second, the mode name was not\n",
        "    translated at all. Third, a fixed word order only works in English.\n",
        "    Now there is one sentence per language with a placeholder.\n",
        "    Seven more duplicate keys were removed and a check was added that\n",
        "    reports duplicate keys at once in future.\n\n",
        "|cff66bbffv2.34.1|r\n",
        "  |cffff9d2eRemoved|r |cffffcc00Fast player info detection|r - one of the parked\n",
        "    switches that the Broadcaster tab openly lists as still without\n",
        "    effect. It was meant to speed up exactly the player info queries\n",
        "    removed in 2.34.0 - so it can no longer be built at all.\n",
        "    The other parked switches stay unchanged.\n\n",
        "|cff66bbffv2.34.0|r\n",
        "  |cffff9d2eRemoved|r |cffffcc00Item level and M+ rating|r - both columns are gone,\n",
        "    along with everything behind them. In four versions they caused\n",
        "    three visible errors - empty columns, an empty inspect window and\n",
        "    red error messages in groups - and delivered two numbers you see\n",
        "    on inspecting anyway.\n",
        "    Also gone: the two switches, the tooltip lines, the GUID store, the\n",
        "    group query, the command /edm pi and three libraries that existed\n",
        "    only for this. About 90 KB less and a whole subsystem less that\n",
        "    can break.\n",
        "    Nothing else changes: bars, the remaining columns, tooltip, combat\n",
        "    note and all display modes stay untouched. The freed width goes\n",
        "    to the other columns.\n\n",
        "|cff66bbffv2.33.1|r\n",
        "  |cffff5555Fix|r |cffffcc00Inspecting showed no gear any more|r and\n",
        "    |cffffcc00red error messages in groups|r - both came from the group\n",
        "    query in 2.33.0, both are gone. Anyone on 2.33.0 should update.\n",
        "    The query started its own inspections and cleared them afterwards.\n",
        "    The clearing emptied the window: the data arrived, the addon took\n",
        "    it and threw it away. The starting produced the red messages, as\n",
        "    the client allows only one inspection and throttles hard.\n",
        "    Both were our fault and both were unnecessary. The reference\n",
        "    starts no inspection and clears none. It only watches when you or\n",
        "    another addon start one. That is exactly what it does now.\n",
        "    Difference in daily use: other players' item levels fill in as soon\n",
        "    as someone is inspected, not on demand. Your own row was never\n",
        "    affected.\n\n",
        "|cff66bbffv2.33.0|r\n",
        "  |cffff5555Fix|r |cffffcc00Item level and M+ were missing almost everywhere|r\n",
        "    - the arena fix before was real but covered only one of two\n",
        "    causes. The bigger one: all data came from a single library that\n",
        "    lets addons talk to each other - so it only knew players who run\n",
        "    the same library. In a random group or outside that is nobody, and\n",
        "    the columns stayed empty although nothing was hidden.\n",
        "    Now three sources feed one shared store:\n",
        "    Your own row comes straight from the game and needs neither group\n",
        "    nor help from others. Group members are inspected directly, as the\n",
        "    reference does - regardless of which addons they have. Rules as\n",
        "    there: never in combat, only in range, one after the other, and an\n",
        "    answer is valid for an hour. The library stays as a third source -\n",
        "    the only one that can still deliver something in the middle of a fight.\n",
        "    The three no longer overwrite each other: each writes only what it\n",
        "    really found.\n",
        "    Unchanged: enemy arena players show nothing. The enemy team cannot\n",
        "    be inspected.\n\n",
        "|cff66bbffv2.32.2|r\n",
        "  |cffff5555Fix|r |cffffcc00Item level and M+ in the arena|r - both were looked up\n",
        "    by name, and in the arena names are protected values an addon may\n",
        "    not read. The lookup was not possible at all, columns and tooltip\n",
        "    stayed empty for the whole match.\n",
        "    Now the lookup goes by GUID first, from a store that is filled\n",
        "    while names are readable - on group change, on zoning and every\n",
        "    time a fight ends. A GUID stays readable when a name no longer is.\n",
        "    This helps beyond the arena: in raids and keystones both values\n",
        "    also vanished on the pull.\n",
        "    Two honest limits: enemy players still show nothing, as this data\n",
        "    only travels within your own group. And a group member with a\n",
        "    protected GUID appears only after the fight - your own row always.\n",
        "  |cffff5555Fix|r |cffffcc00/edm pi crashed in the arena|r - it used names as\n",
        "    table keys, exactly what protected values forbid. It now also\n",
        "    shows the GUID store.\n\n",
        "|cff66bbffv2.32.1|r\n",
        "  |cffffaa00Tweak|r |cffffcc00Twelve unused libraries|r - three of them were even\n",
        "    loaded at start without ever being used. About 590 KB less ballast\n",
        "    and five files fewer to read at login.\n",
        "  |cffff5555Fix|r |cffffcc00Player data in large groups|r - the library for data\n",
        "    exchange lay unloaded in the folder, so the emergency path always\n",
        "    ran - and it does not split overlong messages. It is now loaded\n",
        "    correctly so that item level and rating also arrive in a full raid.\n\n",
        "|cff66bbffv2.32.0|r\n",
        "  |cff55ff55New|r |cffffcc00Item level and M+ can be switched off separately|r\n",
        "    - both used to share one switch; whoever wanted to hide the M+\n",
        "    rating lost the item level too. Now there are two switches. If\n",
        "    you had the old one off you still see neither column - existing\n",
        "    profiles stay unchanged.\n",
        "  |cff55ff55New|r |cffffcc00No M+ switch on Classic|r - on Classic, TBC, Mists and\n",
        "    Wrath there is no M+ rating. The switch is now missing there\n",
        "    entirely instead of standing around without effect; column and\n",
        "    tooltip line go with it.\n\n",
        "|cff66bbffv2.31.3|r\n",
        "  |cffffaa00Tweak|r |cffffcc00Combat note clearly visible|r - it was in muted grey and\n",
        "    smaller than the rows below. Now amber, in full row size and with\n",
        "    an outline. The colour applies only to this line - the neutral\n",
        "    summaries stay calm grey. All \"limited in combat\" messages in the\n",
        "    addon now use the same colour.\n\n",
        "|cff66bbffv2.31.2|r\n",
        "  |cffff5555Fix|r |cffffcc00No tooltip appeared in combat|r - not the note was\n",
        "    missing, the whole tooltip did not come. In combat the name field\n",
        "    delivers a secret value, and the next line concatenated it with\n",
        "    .. That throws - in the first line that touches the name, before\n",
        "    anything is drawn. Everything below, the note too, was unreachable.\n",
        "    It is built with string.format now. In addition a safety net\n",
        "    catches any error and then at least shows the name and the combat\n",
        "    note.\n\n",
        "|cff66bbffv2.31.1|r\n",
        "  |cffffaa00Tweak|r |cffffcc00Combat note secured|r - this time it was not deleted:\n",
        "    text, condition, hand-over and drawing are all present and were\n",
        "    checked. But the text element was never explicitly shown - it is now.\n",
        "    All four links of the chain are anchored in the invariants check\n",
        "    (18 to 21 entries). Anyone who removes one breaks the build.\n\n",
        "|cff66bbffv2.31.0|r\n",
        "  |cffffaa00Tweak|r |cffffcc00No more zeros for what cannot be measured|r - the spell\n",
        "    detail showed \"Hits: 0\", \"Crits: 0\" and \"Max: 0\". Hits, crits,\n",
        "    averages and ranges all come from the combat log, which does not\n",
        "    exist on 12.0 - the interface only delivers total and rate. A zero\n",
        "    claims \"nothing counted\", a dash \"nothing seen\"; both are wrong.\n",
        "    The lines are now omitted there with a note. On Classic, TBC, MoP\n",
        "    and Wrath everything stays as before - there they are real\n",
        "    measurements.\n\n",
        "|cff66bbffv2.30.3|r\n",
        "  |cffff5555Fix|r |cffffcc00Tooltip header restored|r - name and combat note were not\n",
        "    switched off but deleted by a later rebuild. Both are back, and a\n",
        "    new check raises the alarm if something built earlier vanishes -\n",
        "    currently 18 entries.\n",
        "  |cffffaa00Tweak|r |cffffcc00Percent column in combat withdrawn|r - 2.30.2 wanted\n",
        "    to resolve the secret values. That does not work, the column stayed\n",
        "    empty, and it only cost computing time. The honest answer is the\n",
        "    note in the tooltip. Item level and full name still appear in\n",
        "    combat as long as the name is readable.\n\n",
        "|cff66bbffv2.30.2|r\n",
        "  |cffff5555Fix|r |cffffcc00Columns only filled after the fight|r - item level,\n",
        "    percent and the full name hung on a check that says whether the\n",
        "    |cffffffffdamage values|r are secret - and they are for the whole\n",
        "    fight. So everything was hidden exactly when you look.\n",
        "    Item level and name now depend only on whether the name is\n",
        "    readable. The percent value is resolved through the byte rebuild\n",
        "    that the totals of the same bars already run through on every tick.\n\n",
        "|cff66bbffv2.30.1|r\n",
        "  |cffff5555Fix|r |cffffcc00Bars showed no values any more|r - the new columns were\n",
        "    created but never anchored. A text element without an anchor point\n",
        "    is drawn nowhere, so the header was right and the bar empty. The\n",
        "    anchoring lived only in the settings, which new bars never go\n",
        "    through. They are now anchored where they are created.\n\n",
        "|cff66bbffv2.30.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Real columns on the bars|r - on the right there are now\n",
        "    five fixed, right-aligned columns: item level, M+, total, rate,\n",
        "    percent. Before, everything was one composed text, so nothing could\n",
        "    be aligned and the labels ran into each other.\n",
        "    The header is built from the same column list with the same widths\n",
        "    - a label can no longer land above the wrong column. Both use the\n",
        "    font and size of the bars, and the column widths grow with the\n",
        "    font size. Columns disappear with their setting, the others move\n",
        "    up. Item level and M+ no longer stand behind the name - they could\n",
        "    never be flush there.\n\n",
        "|cff66bbffv2.29.3|r\n",
        "  |cffff5555Fix|r |cffffcc00Label row did not match the bars|r - it used the\n",
        "    default font at a fixed size and sat at the window edge. Now it\n",
        "    takes font, style and size of the bars (two points smaller) and\n",
        "    measures a real bar to place \"Player\" exactly above the name - the\n",
        "    position depends on icon size, rank width and skin.\n",
        "    Item level and M+ follow a name of variable length and cannot be\n",
        "    aligned as a column; they therefore stay one reading position\n",
        "    behind \"Player\".\n\n",
        "|cff66bbffv2.29.2|r\n",
        "  |cffff5555Fix|r |cffffcc00Main window file aborted on load|r - the label function\n",
        "    from 2.29.1 stood 251 lines above the declaration it belongs to.\n",
        "    That throws on load, and everything below - the whole main window -\n",
        "    was never defined. The visible error showed up in a foreign addon\n",
        "    because the libraries have been shared since 2.25.0.\n",
        "    A new check finds this class of error before shipping.\n\n",
        "|cff66bbffv2.29.1|r\n",
        "  |cffff5555Fix|r |cffffcc00Tooltip crashed on secret names|r - the check for an\n",
        "    empty name ran before the secret check, and a comparison with a\n",
        "    secret value throws. That is why also\n",
        "    the combat note was missing: not the note, the whole tooltip died\n",
        "    before. In the arena nothing came up on hover.\n",
        "  |cff00cc66NEW|r |cffffcc00Label row under the tabs|r - \"264\" alone says\n",
        "    nothing. Player, item level and M+ on the left, total,\n",
        "    DPS or HPS and percent on the right. Follows the active\n",
        "    switches and the mode. Can be turned off under bar content.\n\n",
        "|cff66bbffv2.29.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Item level and M+ directly on the bars|r - behind the\n",
        "    character name in the main window, subtle and short so that name\n",
        "    and value are still read first. Can be turned off under bar content\n",
        "    as \"Show item level\". Only players who carry the library\n",
        "    themselves appear - it cannot inspect anyone.\n",
        "  |cffffaa00Tweak|r |cffffcc00Combat note now always shown|r - before, only when the\n",
        "    spell list was completely empty. In combat usually only parts are\n",
        "    missing, and partial data without an explanation looks wrong.\n",
        "    The note now stands under the name while the fight runs - next to\n",
        "    the data instead of in place of it.\n\n",
        "|cff66bbffv2.28.1|r\n",
        "  |cffff5555Fix|r |cffffcc00Item level was looked up under the wrong name|r - the\n",
        "    library had the data (ilvl 264, spec 70), the bars showed nothing.\n",
        "    Names here often carry the realm (\"Name-Realm\"), the library only\n",
        "    knows the plain name. Both forms are looked up now. The diagnosis\n",
        "    asked with the one form that works - which hid it for two\n",
        "    versions; it checks both now.\n\n",
        "|cff66bbffv2.28.0|r\n",
        "  |cffff5555Fix|r |cffffcc00\"Spell data not available in combat\" in the arena|r\n",
        "    - the reload was tied to a non-secret GUID. In the arena it is\n",
        "    secret, so the branch was skipped - although three lines further\n",
        "    down stands the resolution built for exactly this. It now resolves first.\n",
        "  |cff00cc66NEW|r |cffffcc00/edm pi|r - shows what the player info library\n",
        "    delivers right now: loaded or not, how many entries it knows, and\n",
        "    item level, specialisation and M+ for you and every group member.\n",
        "    Alone at the dummy there is often nothing - the library collects\n",
        "    group data.\n\n",
        "|cff66bbffv2.27.1|r\n",
        "  |cffff5555Fix|r |cffffcc00Data gone after arena or battleground|r - on leaving you\n",
        "    stay in the group, so the group type changes from arena to party.\n",
        "    That counted as \"joined a new PvE group\" and reset everything.\n",
        "    Now it also checks where you came from.\n",
        "  |cffff5555Fix|r |cffffcc00Automatic reset deleted the history|r - on Retail it\n",
        "    ran the full reset including the fights saved to disk. Automatic\n",
        "    resets now leave them alone; only a deliberate reset deletes all.\n\n",
        "|cff66bbffv2.27.0|r\n",
        "  |cffff5555Fix|r |cffffcc00The spell tooltip never had a header|r - item level,\n",
        "    specialisation and M+ from 2.26.0 were not visible anywhere: they\n",
        "    hang on the header text, which was not drawn at all. Even the\n",
        "    player name was missing. Now the name stands on top with the values\n",
        "    next to it and the summary that was always passed below.\n\n",
        "|cff66bbffv2.26.1|r\n",
        "  |cffff5555Fix|r |cffffcc00Tooltip showed only three targets|r - everything above\n",
        "    vanished silently. In the arena you fight three players plus pets,\n",
        "    so half was missing. Three hard-wired caps in the code, now ten in\n",
        "    one place. Also affected raids and dungeons.\n\n",
        "|cff66bbffv2.26.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Item level, specialisation and M+|r - in the bar\n",
        "    tooltip next to the name, for the whole group. The data comes from\n",
        "    a newly bundled library and arrives with a delay; if something is\n",
        "    missing the line stays empty instead of showing zeros. It delivers\n",
        "    no PvP rating - the M+ number is Blizzard's own season rating.\n",
        "  |cffffaa00Tweak|r |cffffcc00380 KB of unused libraries removed|r - they were in\n",
        "    no load list and did nothing.\n\n",
        "|cff66bbffv2.25.0|r\n",
        "  |cffff5555Fix|r |cffffcc00Addon did not load at all after the library update|r\n",
        "    - the embedded libraries were renamed special copies with \"-EDM\"\n",
        "    names. The new originals register under the usual names, which\n",
        "    aborted the very first line of the core file. In addition six of\n",
        "    fifteen library paths pointed nowhere.\n",
        "    Instead of applying the rename again - which would break at the next\n",
        "    update - the addon now uses the standard names.\n",
        "    Side effect: the slash commands finally register correctly.\n\n",
        "|cff66bbffv2.24.4|r\n",
        "  |cffff5555Fix|r |cffffcc00Window changed its size by itself|r - on every setting\n",
        "    change and on login it jumped back to the shared profile size, even\n",
        "    if it was locked. Cause: dragging the grip saves the size per\n",
        "    window, but applying the settings forced the profile value - and\n",
        "    that runs again on every option. The lock did not help because it\n",
        "    only prevents dragging, not setting in code.\n",
        "    Sizes you dragged yourself are now kept; sliders and size presets\n",
        "    work unchanged.\n\n",
        "|cff66bbffv2.24.3|r\n",
        "  |cffff5555Fix|r |cffffcc00Uptime percentages disagreed|r - 2.24.0 related them to\n",
        "    the fight duration on the bar and in the tooltip, but the breakdown\n",
        "    window kept the share of its own total. The same debuff read\n",
        "    differently before and after the click. Now the same everywhere.\n\n",
        "|cff66bbffv2.24.2|r\n",
        "  |cffff5555Fix|r |cffffcc00Wrath TOC was two builds behind|r - Titan Reforged is\n",
        "    3.80.2 (38002), 38001 was entered. The addon counted as out of date\n",
        "    there and loaded only with the option for outdated addons on. All\n",
        "    other clients were checked against the current numbers and are right.\n\n",
        "|cff66bbffv2.24.1|r\n",
        "  |cffffaa00Tweak|r |cffffcc00Midnight 12.1.0|r - the Retail TOC still listed 120007\n",
        "    next to 120100 from before the patch. 12.1.0 is live, so only\n",
        "    120100 stays in. Mists, TBC and Classic Era are unchanged and\n",
        "    current. Nothing was needed in code for 12.1.0.\n\n",
        "|cff66bbffv2.24.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Uptime in percent of the fight|r - before, this was your\n",
        "    share of your own auras, 100 percent in total. Five debuffs with\n",
        "    full uptime stood at 20 each. Now uptime divided by fight duration,\n",
        "    like in the reference: a debuff that stood the whole fight shows\n",
        "    about 100.\n",
        "  |cff00cc66NEW|r |cffffcc00Deaths listed one by one|r - whoever died three times was\n",
        "    one bar with x3; what the first death happened with could no longer\n",
        "    be seen. Now one bar per death, in time order, with the time on the\n",
        "    bar. The tooltip shows exactly that death. Recordings from before\n",
        "    this update have no time anchor and show the order instead.\n\n",
        "|cff66bbffv2.23.0|r\n",
        "  |cffff5555Fix|r |cffffcc00Tooltip and click showed \"Damage done\" in other\n",
        "    categories|r - whoever switched to potions, say, and looked at or\n",
        "    clicked a bar got the damage breakdown. The tooltip knew only five\n",
        "    modes, the browser fell back to damage for anything unknown. Nine\n",
        "    categories were affected, not four or five. Both now show the\n",
        "    figure that is also in the window - with single lines where there\n",
        "    is data.\n\n",
        "|cff66bbffv2.22.1|r\n",
        "  |cffffaa00Tweak|r |cffffcc00Combat end only once|r - the reference guards its whole\n",
        "    combat-end routine with a single flag: if the fight is already\n",
        "    closed, nothing happens. That is now the one responsible place here too.\n",
        "  |cffff5555Fix|r |cffffcc00Retail had the same error|r - there the start time was\n",
        "    even reset unconditionally and the duration added without any\n",
        "    check. Now behaves like the Classic path.\n\n",
        "|cff66bbffv2.22.0|r\n",
        "  |cffff5555Fix|r |cffffcc00DPS collapses on the boss kill|r - fight time was counted\n",
        "    twice. ENCOUNTER_END closes the segment, after that you often go\n",
        "    into combat again through leftovers - which reset the original pull\n",
        "    time and added the whole fight a second time at the end. Double\n",
        "    duration, half the DPS. Only happened when combat started again\n",
        "    after the kill - hence irregular.\n",
        "  |cffff5555Fix|r |cffffcc00Memory use in raids|r - every actor carried an event\n",
        "    buffer for the death analysis that was never released - with up to\n",
        "    25 kept fights times 25 players that adds up. The death analysis\n",
        "    has had its own copies for long. Now released after every fight. If\n",
        "    needed also lower \"Max segments\" under Combat.\n\n",
        "|cff66bbffv2.21.4|r\n",
        "  |cffff5555Fix|r |cffffcc00The real cause of \"Waiting for combat\"|r - the data was\n",
        "    there all along. When rebuilding the bar text in 2.21.0 I composed\n",
        "    the text with table.concat - which throws on secret values, as\n",
        "    occur in PvP. It is built with string.format again.\n",
        "  |cffffaa00Tweak|r |cffffcc00Render errors are no longer swallowed|r - they now land\n",
        "    in the error log and show up in /edm diag instead of vanishing\n",
        "    silently in a switched-off channel.\n\n",
        "|cff66bbffv2.21.3|r\n",
        "  |cff00cc66NEW|r |cffffcc00/edm dm|r - shows what the game's damage meter\n",
        "    interface returns right now: number of sources, duration and total\n",
        "    for Overall and Current. That tells apart whether no data arrives\n",
        "    or whether the display does not show it.\n\n",
        "|cff66bbffv2.21.2|r\n",
        "  |cffff5555Fix|r |cffffcc00\"Waiting for combat\" stayed forever|r - regression from\n",
        "    2.21.0: when the bar text was rebuilt, a variable declaration got\n",
        "    lost in the Retail path. The build aborted at the first bar, no\n",
        "    bars were created and the window stayed stuck in the empty state -\n",
        "    even in the middle of a fight. Fixed.\n\n",
        "|cff66bbffv2.21.1|r\n",
        "  |cffff5555Fix|r |cffffcc00Crash when building the bar tooltip|r - in PvP the API\n",
        "    delivers spell IDs as secret values, and a table cannot be indexed\n",
        "    with such a value - the access throws instead of simply missing. IDs\n",
        "    are now checked first and if needed rebuilt from the bytes.\n\n",
        "|cff66bbffv2.21.0|r\n",
        "  |cffff5555Fix|r |cffffcc00DPS legible again|r - since 2.16.x the rate was grey and\n",
        "    the percent even darker. That hid the number most people look at,\n",
        "    and overrode your own colour setting. All values use the set text\n",
        "    colour again.\n",
        "  |cff00cc66NEW|r |cffffcc00Total and DPS can be switched separately|r - \"Show\n",
        "    value\" became two switches. If you hide the total, only DPS stands\n",
        "    on the bar. Both are on by default.\n\n",
        "|cff66bbffv2.20.2|r\n",
        "  |cffff5555Fix|r |cffffcc00Spell list showed only two spells|r - on Retail a few\n",
        "    thousand damage stood in the breakdown while the bar above showed\n",
        "    millions. Cause: the function that stores the spell data was renamed\n",
        "    without adjusting the calls - since then it had no caller at all.\n",
        "    Without stored data the list came from a single live query on click\n",
        "    and fell back to another, shorter fight.\n",
        "  |cffffaa00Tweak|r |cffffcc00GUID resolution unified|r - all queries now use the same\n",
        "    order as the reference.\n\n",
        "|cff66bbffv2.20.1|r\n",
        "  |cffff5555Fix|r |cffffcc00The real cause|r - Broadcaster Tools requested the combat\n",
        "    log. Addons lost access to it in 12.0 - this is not a lock during\n",
        "    the arena, it is simply gone. Now it is not requested at all, via a\n",
        "    client check like in the reference.\n",
        "  |cffffaa00Note|r |cffffcc00Event Tracker and Arena DPS bar|r - read only the combat\n",
        "    log and therefore cannot work on 12.0. The settings now say so\n",
        "    instead of offering a switch without effect. The Action Tracker is\n",
        "    not affected and keeps running.\n\n",
        "|cff66bbffv2.20.0|r\n",
        "  |cffff5555Fix|r |cffffcc00Error message in PvP finally gone|r - pcall cannot catch\n",
        "    the lock - the client blocks below Lua and reports it anyway.\n",
        "    Broadcaster Tools now registers its events once on load; switching\n",
        "    on and off only sets a flag.\n\n",
        "|cff66bbffv2.19.2|r\n",
        "  |cffff5555Fix|r |cffffcc00Blocked registrations are caught up|r - 2.19.1 only\n",
        "    skipped them, so an option switched on during the arena stayed dead\n",
        "    until /reload. It now takes effect as soon as the lock falls.\n\n",
        "|cff66bbffv2.19.1|r\n",
        "  |cffff5555Fix|r |cffffcc00Error flood in PvP|r - 'protected function\n",
        "    RegisterEvent' when switching Broadcaster options in a match. All\n",
        "    registrations that can run during a match are now secured.\n\n",
        "|cff66bbffv2.19.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Sound on boss kill / wipe|r - two different cues\n",
        "    depending on the outcome. Can be switched off separately under\n",
        "    Settings > Combat > Sound.\n",
        "  |cffff5555Fix|r |cffffcc00Sound module was dead|r - Core/Sounds.lua was in no TOC and\n",
        "    never loaded; the presets were missing too. EDM effectively had no\n",
        "    sounds at all. Both are back. Combat start/end stay off on purpose.\n\n",
        "|cff66bbffv2.18.1|r\n",
        "  |cffff5555Fix|r |cffffcc00Previews all looked the same|r - the code read a skin\n",
        "    property that does not exist; all bars fell back to the same\n",
        "    default. Now every tile shows the skin's real texture, bar\n",
        "    background, border and title bar.\n\n",
        "|cff66bbffv2.18.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Skin picker with preview|r - instead of a list of 31\n",
        "    names now a grid: every tile shows background, bar and accent of\n",
        "    the skin. You see what you choose.\n",
        "  |cffff5555Fix|r |cffffcc00Preview was locked away|r - it existed, but only in the\n",
        "    setup wizard. Now both places share the same code.\n\n",
        "|cff66bbffv2.17.2|r\n",
        "  |cffff5555Fix|r |cffffcc00Lock bigger again|r - now 32x32.\n\n",
        "|cff66bbffv2.17.1|r\n",
        "  |cffff5555Fix|r |cffffcc00Lock was too small|r - 13x13 was the reference's size,\n",
        "    whose artwork is drawn for it. The Blizzard lock is not. Now 22x22.\n\n",
        "|cff66bbffv2.17.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Group button completely new|r - modelled on the reference:\n",
        "    no box any more, just the bare lock, 13x13 instead of 18x18, sits\n",
        "    above the size grip in the corner.\n",
        "  |cffff5555Fix|r |cffffcc00Visibility was the wrong way round|r - it was always\n",
        "    there and vanished on hover. Now invisible and appears only when the\n",
        "    mouse is over the window.\n\n",
        "|cff66bbffv2.16.4|r\n",
        "  |cffff5555Fix|r |cffffcc00Odd decimal places|r - e.g. '330.37142857143 HPS' is now\n",
        "    rounded.\n",
        "  |cffff5555Fix|r |cffffcc00Bar look now on Retail too|r - the change from 2.16.1\n",
        "    sat in the wrong code path and was never visible there. Brackets\n",
        "    out, rate muted.\n\n",
        "|cff66bbffv2.16.3|r\n",
        "  |cffff5555Fix|r |cffffcc00Detail window: text collision|r - same error as on the\n",
        "    bars: the name ran into value and percent. The target bars had no\n",
        "    limit at all.\n\n",
        "|cff66bbffv2.16.2|r\n",
        "  |cff00cc66Design|r |cffffcc00Lock symbol recognisable|r - the small button at the\n",
        "    bottom right was only a dot in a box; now bigger and visible as a\n",
        "    lock in its original colour.\n\n",
        "|cff66bbffv2.16.1|r\n",
        "  |cff00cc66Design|r |cffffcc00Bar text graded|r - total bright, rate muted, share\n",
        "    even subtler; brackets out.\n",
        "  |cff00cc66Design|r |cffffcc00Toolbar unified|r - mode, team and segment with the same\n",
        "    size and line; the mode recognisable as a button.\n",
        "  |cffff5555Fix|r |cffffcc00Name collided with value|r - the name reserved a fixed\n",
        "    72px; long values grew over it. Now the row divides exactly.\n",
        "  |cffff5555Fix|r |cffffcc00Settings: text under switches|r - long descriptions ran\n",
        "    under the switch, now wrapped.\n\n",
        "|cff66bbffv2.16.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Avoidance for tanks|r - new tab in the detail window:\n",
        "    dodge, parry, block and absorbs per attacker, with rate and\n",
        "    prevented amounts in the tooltip.\n",
        "  |cff00cc66NEW|r |cffffcc00I am a tank|r - switch under Settings > Combat. Needed\n",
        "    on Classic Era and TBC, where there are no assigned roles.\n\n",
        "|cff66bbffv2.15.0|r\n",
        "  |cffff5555Fix|r |cffffcc00Overkill like the reference|r - subtracted from the\n",
        "    killing blow only in instances, outside the full hit counts.\n",
        "  |cffff5555Fix|r |cffffcc00Brewmaster staggering|r - the absorbed part is not\n",
        "    counted twice in damage taken (MoP).\n",
        "  |cffff5555Fix|r |cffffcc00Buff uptime rules|r - only self buffs and the\n",
        "    reference's special cases, no longer everything.\n",
        "  |cff00cc66NEW|r |cffffcc00Pre-pull buffs|r - active self buffs are recorded at\n",
        "    combat start; permanent auras and 1h buffs with full uptime are\n",
        "    dropped as noise.\n\n",
        "|cff66bbffv2.14.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Buffs received|r - buffs from other players (e.g.\n",
        "    Power Infusion) now run with their own clock on the receiver and\n",
        "    appear as 'Spell [Caster]' in the buff uptime list.\n",
        "  |cffff5555Fix|r |cffffcc00Damage taken by spell|r - now one row per spell for the\n",
        "    whole group (incl. melee), no more player ranking.\n",
        "  |cff00cc66NEW|r |cffffcc00Ready for 12.1|r - the TOC also declares 120100; the Era\n",
        "    client additionally gets a _Classic variant.\n\n",
        "|cff66bbffv2.13.0|r\n",
        "  |cffff5555Fix|r |cffffcc00Aura uptime calculated correctly|r - one clock per spell\n",
        "    as in the reference, a refresh is no longer discarded.\n",
        "  |cffff5555Fix|r |cffffcc00Killing blows|r - now counts enemies killed per enemy\n",
        "    name, no longer a player's last hit.\n",
        "  |cffff5555Fix|r |cffffcc00Auras & void zones|r - one row per hostile debuff on the\n",
        "    group (uptime + damage), not per player.\n",
        "  |cffff5555Fix|r |cffffcc00Classic Era / SoD 1.15.9|r - interface raised to 11509;\n",
        "    before it counted as out of date and loaded only with the tick.\n",
        "  |cffff5555Fix|r |cffffcc00MoP Classic TOC|r - was named _MoP and never read by the\n",
        "    client; now correctly _Mists (counted as out of date).\n\n",
        "|cff66bbffv2.12.1|r\n",
        "  |cffff5555Fix|r |cffffcc00Damage taken by spell|r - now really groups per spell\n",
        "    instead of per source.\n\n",
        "|cff66bbffv2.12.0|r\n",
        "  |cffff5555Change|r |cffffcc00Exact attribute parity|r - Classic/TBC/MoP now shows\n",
        "    exactly the reference's modes, nothing invented.\n",
        "  |cffff5555Out|r |cffffcc00Invented resources|r - total resources and generated\n",
        "    focus removed (the reference does not have them).\n",
        "  |cffff5555Out|r |cffffcc00Threat & casts|r - removed on Classic (not part of the\n",
        "    reference attributes); on Retail they stay.\n\n",
        "|cff66bbffv2.11.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Full attribute parity|r - all remaining modes on\n",
        "    Classic/TBC/MoP: auras & void zones, damage taken (spells), enemy\n",
        "    healing, other resources, alternate power and cooldowns (with\n",
        "    breakdown).\n\n",
        "|cff66bbffv2.10.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Killing blows|r - final blows against enemies,\n",
        "    credited to the last attacker.\n",
        "  |cff00cc66NEW|r |cffffcc00Absorbed healing|r - healing swallowed by heal-absorb\n",
        "    shields as its own view.\n",
        "  |cff00cc66NEW|r |cffffcc00Buff/debuff uptime|r - how long buffs and debuffs were\n",
        "    active (m:ss + breakdown).\n\n",
        "|cff66bbffv2.9.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Resource modes|r - new category on Classic/TBC/MoP:\n",
        "    generated rage, energy, runic power, focus and mana - with\n",
        "    breakdown per spell in the browser.\n",
        "  |cff00cc66NEW|r |cffffcc004th column in the mode menu|r - only on the Classic\n",
        "    clients (Retail 12.0 does not deliver this data).\n\n",
        "|cff66bbffv2.8.2|r\n",
        "  |cffff5555Fix|r |cffffcc00Arena crash fixed|r - secret enemy names (PvP) broke the\n",
        "    segment list.\n\n",
        "|cff66bbffv2.8.1|r\n",
        "  |cffff5555Fix|r |cffffcc00Bar crash fixed|r - error in the bar update (the settings\n",
        "    cache was never initialised).\n\n",
        "|cff66bbffv2.8.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Browser: all modes|r - damage taken / avoidable damage\n",
        "    (sources), overhealing, absorbs, casts, interrupts & dispels now\n",
        "    have their own views.\n",
        "  |cffff5555Fix|r |cffffcc00Dead segments out|r - empty segments without combat data\n",
        "    no longer appear as a chip or in the menu.\n",
        "  |cff00cc66NEW|r |cffffcc00Fully translated|r - all new texts now in Russian,\n",
        "    Italian, Spanish & Chinese too.\n\n",
        "|cff66bbffv2.7.7|r\n",
        "  |cffff5555Fix|r |cffffcc00Target inversion correct|r - fetched via\n",
        "    sourceCreatureID (guid=nil), entry per attacker taken over\n",
        "    directly, percent = share of the enemy total.\n\n",
        "|cff66bbffv2.7.6|r\n",
        "  |cffff5555Fix|r |cffffcc00Target inversion repaired|r - the detail of each enemy is\n",
        "    now queried (attackers are in the spell details). Tooltip + browser\n",
        "    + targets tab.\n\n",
        "|cff66bbffv2.7.5|r\n",
        "  |cffff5555Fix|r |cffffcc00Targets on Retail|r - CLEU is locked on 12.0; targets now\n",
        "    come via EnemyDamageTaken inversion from the Blizzard API: in the\n",
        "    mouseover tooltip AND in the browser.\n",
        "  |cff00cc66NEW|r |cffffcc00Browser scalable|r - grip at the bottom right, the spell\n",
        "    list grows with the window height.\n\n",
        "|cff66bbffv2.7.4|r\n",
        "  |cff00cc66NEW|r |cffffcc00Targets in all modes|r - healing now records heal targets\n",
        "    (was missing completely!), damage taken shows SOURCES, casts &\n",
        "    the Overall segment have the section too.\n\n",
        "|cff66bbffv2.7.3|r\n",
        "  |cffff5555Fix|r |cffffcc00Browser empty on Retail|r - the spell list now falls back\n",
        "    to the Blizzard API when CLEU could not record anything\n",
        "    (restricted). Tooltips included.\n\n",
        "|cff66bbffv2.7.2|r\n",
        "  |cffff5555Fix|r |cffffcc00Empty spell/target data|r - the recording was hidden\n",
        "    behind profile flags and thus often OFF. Now always on (new fights\n",
        "    fill normally).\n",
        "  |cff00cc66NEW|r |cffffcc00Browser redesign|r - own layout: player & segment chips\n",
        "    on top, spells on the left, overview panel on the right\n",
        "    (total/DPS/active%/max hit, top targets, utility counters).\n",
        "  |cffff5555Fix|r 0-value spells (Heroic Leap) filtered.\n\n",
        "|cff66bbffv2.7.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Breakdown browser|r - a click on a bar opens the big\n",
        "    4-pane layout: players on the left, segments bottom left, spells in\n",
        "    the middle (hover=tooltip, click=detail), targets below.\n",
        "    Shift-click = old stats window.\n",
        "  |cffff5555Gone|r |cffffcc00Casts column|r removed from the tooltip; the spell list\n",
        "    shows all spells again (old limit of 6 lifted).\n\n",
        "|cff66bbffv2.6.7|r\n",
        "  |cffff5555Fix|r |cffffcc00Tooltip showed session values|r (MoP/Classic) - bar 140K,\n",
        "    tooltip 5.2M: the tooltip pulled Blizzard session data instead of\n",
        "    our fight segment. Now the same source everywhere.\n\n",
        "|cff66bbffv2.6.6|r\n",
        "  |cff00cc66NEW|r |cffffcc00Targets in the spell tooltip|r - under the spell list the\n",
        "    tooltip now shows the top 3 targets with value, DPS and share in\n",
        "    percent (own bars, like the spells).\n\n",
        "|cff66bbffv2.6.5|r\n",
        "  |cff00cc66Update|r Client versions (18.07.26): TBC |cffffcc002.5.6|r,\n",
        "    Wrath interface corrected (38001). Rest current.\n\n",
        "|cff66bbffv2.6.4|r\n",
        "  |cff00cc66NEW|r |cffffcc00Interrupt/dispel tooltips|r - hovering shows what was\n",
        "    interrupted/dispelled with (with count + target spell).\n",
        "  |cff00cc66NEW|r |cffffcc00Reflect counts|r - reflected damage is credited to the\n",
        "    reflector (before, dropped completely).\n",
        "  |cff00cc66NEW|r |cffffcc00Heal absorb|r - denied healing (Necrotic etc.) is\n",
        "    recorded, 'Denied' in the spell detail panel.\n",
        "  |cff00cc66NEW|r |cffffcc00Colour by spell school|r works now (Settings >\n",
        "    Colours). The segment menu shows fight duration.\n\n",
        "|cff66bbffv2.6.3|r\n",
        "  |cffff5555Fix|r |cffffcc00Shields in the heal breakdown|r (Classic) - Power Word:\n",
        "    Shield & co. now appear in the healer's spell list. Mechanic\n",
        "    shields (Purgatory etc.) no longer count.\n\n",
        "|cff66bbffv2.6.2|r\n",
        "  |cffff5555Fix|r |cffffcc00Absorbed damage counts|r - damage now includes the part\n",
        "    absorbed by shields (before too low with absorb shields). Now\n",
        "    agrees with other meters.\n\n",
        "|cff66bbffv2.6.1|r\n",
        "  |cff00cc66NEW|r |cffffcc00Functional modes|r - CC breaks, resurrections, friendly\n",
        "    fire & healing received always showed 0 - now with real data + in\n",
        "    the mode menu (Classic only).\n\n",
        "|cff66bbffv2.6.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Death recap|r - in Deaths mode the tooltip now shows a\n",
        "    play-by-play timeline: killing blow + last events before death\n",
        "    (damage red, healing green, with time).\n",
        "  |cffff5555Fix|r |cffffcc00Tooltip covered the bars|r - now appears on the side with\n",
        "    room instead of over the list.\n",
        "  |cffff5555Fix|r |cffffcc00Boss split on RP|r (Balnazzar/Voss at 0%) - the fight\n",
        "    only ends when the whole group is out (also without encounter\n",
        "    events, covers SoD dungeon bosses).\n",
        "  |cffff5555Fix|r After a boss kill the last fight stays visible (no empty\n",
        "    'Waiting for combat' any more on MoP).\n\n",
        "|cff66bbffv2.5.8|r\n",
        "  |cffff5555Fix|r |cffffcc00Creating a new profile|r did not work on Classic/TBC/\n",
        "    Wrath/MoP (button did nothing). CreateProfile only existed on\n",
        "    Retail - now uses AceDB SetProfile. (Thanks Furion!)\n\n",
        "|cff66bbffv2.5.7|r\n",
        "  |cff00cc66NEW|r |cffffcc00Spell tooltips on Retail|r - spells in the breakdown\n",
        "    window had NO tooltip on Retail. Now: total, DPS, share %,\n",
        "    overkill, avoidable/deadly + casts/per cast. In PvE additionally\n",
        "    the full breakdown (normal/crit, min-max) as on Classic + a click\n",
        "    opens the detail panel.\n\n",
        "|cff66bbffv2.5.6|r\n",
        "  |cff00cc66NEW|r |cffffcc00More spell details|r - in the breakdown window: normal vs\n",
        "    crit hits separately (count/avg/min-max), casts & damage per cast\n",
        "    - in the spell tooltip AND in the detail panel (click a spell).\n",
        "    Healing: overhealing, effective %, per spell. Classic/TBC/Wrath/MoP.\n\n",
        "|cff66bbffv2.5.5|r\n",
        "  |cffff5555Fix|r |cffffcc00Keep data on reload|r - Classic lost all segments on\n",
        "    /reload. Now fight data is saved & restored (all versions).\n",
        "    Setting under Settings > Combat.\n",
        "  |cffff5555Fix|r |cffffcc00Font size on Classic/SoD|r - the bar font ignored the\n",
        "    chosen size after reload until a slider was moved. Applies\n",
        "    directly now.\n\n",
        "|cff66bbffv2.5.4|r\n",
        "  |cffff5555Fix|r |cffffcc00Crit rate on DoT spells|r (TBC Fireball): the DoT ticks\n",
        "    (which cannot crit) distorted the crit rate. The crit value is now\n",
        "    computed from direct hits only, ticks shown separately. (Thanks\n",
        "    FurionStormrage!)\n\n",
        "|cff66bbffv2.5.3|r\n",
        "  |cff00cc66NEW|r |cffffcc00Zebra stripes|r - alternating row backgrounds for better\n",
        "    legibility.\n",
        "  |cff00cc66NEW|r |cffffcc00Pulse on #1|r - the gold accent pulses gently.\n",
        "  |cff00cc66NEW|r |cffffcc00Empty hint|r - 'Waiting for combat...' instead of an\n",
        "    empty window when there is no data.\n",
        "  |cff00cc66Better|r Class colour background brighter & cleaner.\n",
        "    All can be turned off under Settings > Bars.\n\n",
        "|cff66bbffv2.5.2|r\n",
        "  |cff00cc66NEW|r |cffffcc00Spec icons|r on Retail - bars show the specialisation\n",
        "    (e.g. Frost Mage) instead of a generic class icon. Falls back to\n",
        "    the class icon when unknown.\n",
        "  |cff00cc66NEW|r |cffffcc00Highlight place 1|r - golden edge accent on the #1\n",
        "    bar. Can be turned off under Settings > Bars.\n",
        "  |cff00cc66NEW|r |cffffcc00Mode accent|r - the title bar's accent line takes the\n",
        "    mode colour: red=damage, green=healing, violet=utility.\n\n",
        "|cff66bbffv2.5.1|r\n",
        "  |cff00cc66Update|r Support for patch |cffffcc0012.0.7|r (Midnight).\n\n",
        "|cff66bbffv2.5.0|r\n",
        "  |cff00cc66NEW|r |cffffcc00Key bindings|r - under ESC > Options > Key Bindings >\n",
        "    AddOns freely assignable: meter on/off, show, hide, settings. Each\n",
        "    player picks their own key.\n",
        "  |cff00cc66NEW|r |cffffcc00Start hidden|r (Settings > General): the meter stays\n",
        "    hidden on login, show it with a key.\n",
        "  |cffff5555Fixed|r |cffffff66Report to Chat|r posted no data on Retail. Now reads\n",
        "    the displayed segment (Current/Overall/old fight) + falls back to\n",
        "    C_DamageMeter if the CLEU DB is empty.\n",
        "  |cff00cc66Update|r MoP Classic 5.5.4, all clients current.\n",
        "  |cffff5555Fixed|r |cffffff66PvP crash:|r SecretValue taint in the tooltip cache\n",
        "    key. 26x errors when hovering bars in arena/BG. tostring(secret\n",
        "    guid) gave a secret string, then the == comparison tainted the\n",
        "    execution. Now: a _plain() helper at both cache key places, falls\n",
        "    back to bar.plainGUID when present.\n",
        "  |cffff5555Fixed|r |cffffff66PvP crash 2:|r secret spellID as a table key in the\n",
        "    casts counter. Indexing with a secret key crashes - now checked\n",
        "    first via CastCountText().\n\n",
        "|cff66bbffv2.4.27|r\n",
        "  |cffff5555Fixed|r |cffffff66Heal tooltip did not show absorb spells|r\n",
        "    (e.g. Power Word: Shield). We now query HealingDone + Absorbs and\n",
        "    merge both - plus sorting by amount descending so a big shield\n",
        "    does not land under small heals.\n\n",
        "|cff66bbffv2.4.26|r\n",
        "  |cffffaa00Revert|r my broken math \"fixes\" to the working reference v2.4.15:\n",
        "    - Utils.lua / ResolveNumber: simple two-path (plain -> tonumber,\n",
        "      secret -> byte rebuild). My AbbreviateNumbers path returned 0 -\n",
        "      hence \"0 DPS\" during combat.\n",
        "    - MainFrame Abbr: SecretValues -> AbbreviateNumbers, plain ->\n",
        "      FormatNumber.\n",
        "    - Graph: strategy DB first, then UI-fed values.\n",
        "  Visual stuff (hero logo, pills, bar gloss, status bar, ESC menu\n",
        "  button) stays in - it was never the problem.\n\n",
        "|cff66bbffv2.4.25|r\n",
        "  |cffffaa00Revert|r my v2.4.23/24 \"fixes\" - they had own math derivations\n",
        "    that did not match Blizzard's API.\n",
        "  Now 1:1 by the Blizzard API:\n",
        "    - Per-spell DPS = |cffd0d0d0sp.amountPerSecond|r directly (no\n",
        "      amount/duration any more).\n",
        "    - With empty combatSources: bail silently. No synthesis, no CLEU\n",
        "      fallback.\n",
        "  Consequence: a short no-data phase during the SecretValue\n",
        "  restriction (arena/BG start) is expected. Every addon on 12.0 has it.\n\n",
        "|cff66bbffv2.4.24|r\n",
        "  |cffff5555Fixed|r |cffffff66Per-spell DPS did not match Blizzard|r:\n",
        "    We read spell.amountPerSecond from the API (a different value than\n",
        "    Blizzard's own UI uses). E.g. \"4.3K DPS\" for us vs \"3.7K\" in\n",
        "    Blizzard's meter for the same spell. Now we compute like Blizzard:\n",
        "    |cffd0d0d0amount / session.durationSeconds|r. Detail window,\n",
        "    tracker tooltip cache and lazy fetch are all switched over.\n\n",
        "|cff66bbffv2.4.23|r\n",
        "  |cffff5555Fixed|r |cffffff66Data only after combat in the tracker|r - PvP/arena\n",
        "    returns session.combatSources empty while SecretValues are active.\n",
        "    UpdateBarsFromDamageMeter jumped out at sourceCount=0 - fallback\n",
        "    to the DB path, which has been empty since the CLEU disable\n",
        "    (v2.4.8).\n",
        "    Fix: synthesises a 1-row local player source from\n",
        "    session.totalAmount + session.amountPerSecond when the sources\n",
        "    array is empty. You now see your own bar live during combat.\n\n",
        "|cff66bbffv2.4.22|r\n",
        "  |cffff5555Fixed|r |cffffff66Taint crash \"attempt to get length of local 'str'\"|r\n",
        "    spam in UpdateBarsFromDamageMeter. AbbreviateNumbers returns a\n",
        "    tainted string for SecretValues - my `#str > 0` check was not in a\n",
        "    pcall. Now: all taint-sensitive ops in pcall, byte extract via\n",
        "    string.byte (the only taint-safe API).\n\n",
        "|cff66bbffv2.4.21|r\n",
        "  |cffff5555Fixed|r |cffffff66Tracker shows 0 during combat|r - the last\n",
        "    ResolveNumber change returned 0 when the SecretValue slow path got\n",
        "    no parseable number. Now: first through Blizzard's\n",
        "    AbbreviateNumbers + ParseAbbrev (handles SecretValues cleanly),\n",
        "    slow path only as the last fallback.\n",
        "  |cffff5555Fixed|r |cffffff66Graph with its own calculation|r - sliding window out\n",
        "    again. The graph now mirrors 1:1 the DPS/HPS rate the tracker is\n",
        "    showing.\n",
        "  |cffff5555Fixed|r |cffffff66Version label \"in the air\"|r at the bottom of the\n",
        "    sidebar - now anchored to the bottom with a divider line above the\n",
        "    label.\n\n",
        "|cff66bbffv2.4.20|r\n",
        "  |cffff5555Fixed|r |cffffff66Graph always showed the same DPS|r - it computed a\n",
        "    cumulative average (total/duration). Now a 3-second sliding window\n",
        "    - the line moves with burst/lull cycles like a real DPS meter.\n",
        "  |cffff5555Fixed|r |cffffff66Tracker showed \"10K\" instead of \"10.4K\"|r DPS -\n",
        "    the Abbr shortcut bypassed Utils.FormatNumber for SecretValues.\n",
        "    Now always one decimal.\n",
        "  |cffff5555Fixed|r |cffffff66Bar tooltip vs bar total did not match|r (tooltip sum >\n",
        "    bar value). The cache key hung on segmentIndex, but a new pull\n",
        "    keeps segmentIndex=0. The cache now contains the Blizzard session\n",
        "    ID, which changes per fight.\n\n",
        "|cff66bbffv2.4.19|r\n",
        "  |cffff5555Fixed|r Graph showed |cffff8888\"xE2x8FxB1 :43\"|r at the bottom right\n",
        "    instead of a clock - the stopwatch glyph is not in the standard\n",
        "    fonts. Now a font-safe bullet.\n",
        "  |cffffaa00Tweak|r The Y axis now has split accent stripes: red on top\n",
        "    (DPS), green below (HPS). Plus a subtle white stripe on the X axis.\n\n",
        "|cff66bbffv2.4.18|r\n",
        "  |cff00cc66NEW|r |cffff8c00Tracker title bar mini logo|r:\n",
        "    Compact 18x18 version of the hero logo - fire gradient\n",
        "    + 3 rising damage bars.\n",
        "  |cffffaa00Tweak|r Tracker bars now have |cffd0d0d0gloss|r on top +\n",
        "    |cff333333shadow|r below for real depth (before, covered by the\n",
        "    StatusBar fill).\n",
        "  |cffffaa00Tweak|r Status bar at the bottom: |cffd0a060clock|r glyph + warm\n",
        "    gold for combat time, small accent stripes flank the time,\n",
        "    |cff8890a0Total:|r label dimmed + value white.\n\n",
        "|cff66bbffv2.4.17|r\n",
        "  |cff00cc66NEW|r |cffff8c00Hero logo|r in the settings title bar:\n",
        "    44x44 emblem with a fire gradient (yellow to navy), 5 rising\n",
        "    damage bars in the shield, top sheen + outer glow.\n",
        "    Fully procedural in Lua - no .png dependency.\n",
        "    Stacked next to the emblem: |cffffaa55EPIC|r small on top,\n",
        "    |cffffe6c0DAMAGE METER|r large below.\n\n",
        "|cff66bbffv2.4.16|r\n",
        "  |cffff5555Fixed|r ESC menu button was barely visible (overlapped at the top\n",
        "    by \"Options\"). The anchor was on a nil button. The button now\n",
        "    repositions on every menu open - finds the lowest visible button\n",
        "    (SUI / Arena Core too!) and hangs below it.\n",
        "  |cff00cc66NEW|r |cffffaa66Tagline banner|r under the title - rotates through\n",
        "    5 EDM slogans. In the Arena theme an orange to purple wash like\n",
        "    ArenaCore.\n",
        "  |cff00cc66NEW|r Version footer at the bottom of the sidebar (\"EpicDM v...\").\n\n",
        "|cff66bbffv2.4.15|r\n",
        "  |cffff5555Fixed|r |cffffff66Light mode|r was unreadable - dark accent gradients\n",
        "    from v2.4.13 overrode the light cards. Now theme-aware: light =\n",
        "    subtle accent, dark = as before. Text outline theme-aware too.\n",
        "  |cff00cc66NEW|r |cffff8c00ESC menu button|r \"|cff4dc8ffEpic|r|cffff8c00DM|r\":\n",
        "    the in-game ESC menu now has an EDM entry (like SUI / Arena Core).\n",
        "    A click opens the settings directly.\n",
        "  |cff00cc66NEW|r |cffaa55ffArena theme|r inspired by ArenaCore:\n",
        "    the theme toggle now cycles |cffffd166dark > light > arena|r\n",
        "    > dark. Arena = deep purple, yellow hover highlights,\n",
        "    thick 2px purple section borders, UPPERCASE section titles in the\n",
        "    accent colour.\n\n",
        "|cff66bbffv2.4.14|r\n",
        "  |cffff5555Fixed|r Tracker title showed the mode name twice (in the title\n",
        "    bar AND in the toolbar button below). The title is now just the\n",
        "    brand (\"Epic DM\").\n",
        "  |cffff5555Fixed|r Detail header pills: |cffff8888DPS/HPS = 0|r although the\n",
        "    spell rows showed correct values. Now uses session.durationSeconds\n",
        "    as the primary divisor instead of the DB segment duration.\n",
        "  |cffff5555Fixed|r |cffffff66Endless float DPS|r (\"777.76580810547\") on spells\n",
        "    under 1k DPS - Abbr() now always routes through Utils.ResolveNumber\n",
        "    before formatting.\n",
        "  |cffffaa00Tweak|r Spell bars now have visible depth: gloss on top +\n",
        "    shadow below + edge highlight lie above the StatusBar fill instead\n",
        "    of hidden under it.\n\n",
        "|cff66bbffv2.4.13|r\n",
        "  |cffff5555Fixed|r Toolbar text in the meter title bar overlapped -\n",
        "    \"Damage Done\", \"Team\" and \"Current\" lay on top of each other. The\n",
        "    mode button now adapts to the label width automatically, bigger\n",
        "    gaps between the buttons.\n",
        "  |cff00cc66NEW|r Reusable widgets:\n",
        "    - |cff89b4faEDM.Widgets:CreateStatPill|r - the pill from the detail\n",
        "      window as a standalone widget.\n",
        "    - |cff89b4faEDM.Widgets:CreateSectionBar|r - horizontal section\n",
        "      header in the same pill style.\n",
        "  |cffffaa00Tweak|r Settings section headers take over the pill look:\n",
        "    accent stripes top/bottom/left + accent-tinted gradient. The hover\n",
        "    state intensifies all three stripes instead of only dimming the\n",
        "    background.\n\n",
        "|cff66bbffv2.4.12|r\n",
        "  |cffffaa00Tweak|r |cffff8888INT / DSP|r pill was confusing (sounded like\n",
        "    DPS) -> now two separate pills: |cff66ccffINTERRUPTS|r and\n",
        "    |cff99ccffDISPELS|r with their own accent colours.\n",
        "  |cffff5555Fixed|r Header DPS/HPS showed 0 although the spell rows were\n",
        "    right - C_DamageMeter.amountPerSecond is often nil/0/secret for\n",
        "    Overall/expired sessions. The header now computes total/duration\n",
        "    as a fallback.\n",
        "  |cffff5555Fixed|r |cffffd166Targets|r tab was empty - we had disabled CLEU in\n",
        "    2.4.8, actor.targets was empty. The tab now inverts\n",
        "    C_DamageMeter.EnemyDamageTaken and filters from the enemy's view\n",
        "    which targets this player attacked (with hits, DPS, %).\n",
        "  |cffffaa00Tweak|r Pills now have two accent stripes (top+bottom) plus a\n",
        "    depth-tinted background gradient. Active pills look \"lit\", zero\n",
        "    pills step back more clearly.\n",
        "  |cffffaa00Tweak|r Window default 460x560 -> 520x580 for the 6-pill row.\n\n",
        "|cff66bbffv2.4.11|r\n",
        "  |cffff5555Fixed|r Bar tooltip showed |cffff8888wrong spells|r from the wrong\n",
        "    player (e.g. warlock spells under a monk bar). The bar pool recycles\n",
        "    bars, but the spell cache was not invalidated. Now every cache entry\n",
        "    is tagged with a guid|mode|segment key; on mismatch it is\n",
        "    invalidated.\n",
        "  |cffff5555Fixed|r 14x SecretValue crash in the bar tooltip spell loop\n",
        "    (MainFrame.lua:2916) - Utils.ResolveNumber now handles secrets\n",
        "    robustly.\n",
        "  |cffff5555Fixed|r |cffffff66Endless float DPS|r like \"687.46350097656\" at small\n",
        "    values - same root cause. Plus a new spell row layout: value large on\n",
        "    top, DPS+% small below.\n",
        "  |cffff5555Fixed|r |cffff8888/edm mem|r crash - Midnight 12.0 moved GetNumAddOns\n",
        "    &c. under C_AddOns.\n",
        "  |cff00cc66NEW|r The debug console now catches error tables properly -\n",
        "    reads BugGrabber's .msg field, shows 6 instead of 3 stack lines. New\n",
        "    command |cff89b4fa`last`|r dumps the last error completely (message +\n",
        "    stack + locals). BugSack is no longer needed.\n",
        "  |cffffaa00Tweak|r Pills in the detail header dim themselves at value 0 -\n",
        "    the eye skips empty stats.\n\n",
        "|cff66bbffv2.4.10|r\n",
        "  |cff00cc66NEW|r Detail window completely reworked:\n",
        "    - Larger class colour halo behind the icon, wide class accent at the\n",
        "      top of the header.\n",
        "    - Instead of a squeezed pipe line now 5 |cffffd166stat pills|r:\n",
        "      Damage, Healing, Absorbs, Deaths, Int/Dsp - each with its own\n",
        "      coloured top accent.\n",
        "    - |cffffd166Tabs as a segmented control|r with a type-specific accent\n",
        "      colour (damage red, healing green, ...). Hover state, active\n",
        "      state with tinted gradient + accent strip.\n",
        "    - |cffffd166Ability bars|r: multi-layer rendering with gloss/shadow,\n",
        "      larger icon with border, |cffffd700gold|r/|cffcccccfsilver|r/\n",
        "      |cffcd7f32bronze|r rank badge on the top 3. Hits/crits in their own\n",
        "      sub-line.\n",
        "    All functions / signatures / data flow unchanged.\n\n",
        "|cff66bbffv2.4.9|r\n",
        "  |cffff5555Fixed|r Tooltip auf Player-Bars zeigte 0/0/0 w\195\164hrend Combat\n",
        "    auf Retail \226\128\148 erst nach Combat-Ende kamen die richtigen\n",
        "    Werte. Tooltip fragt C_DamageMeter jetzt live ab statt\n",
        "    die genullte actorData-Stub-Zeile zu lesen. SecretValue-\n",
        "    safe (PvP-tauglich).\n",
        "  |cff00cc66NEW|r 8 skins (23 \226\134\146 31):\n",
        "    |cff66ff66Terminal|r (CRT phosphor), |cffff99ccSakura|r (rose pastel),\n",
        "    |cffff3344Bloodforge|r (DK runic), |cffff66ccVaporwave|r (Y2K sunset),\n",
        "    |cffccc8a0Newsprint|r (paper+ink), |cffffaa33Tactical|r (HUD amber),\n",
        "    |cffeeee20Brutalist|r (raw concrete), |cffff2266Glitch|r (broken LCD).\n",
        "  |cff00cc66NEW|r Procedural statusbar palettes \226\128\148 Sunset, Ocean,\n",
        "    Toxic, Ember, Aurora generated in Lua, no .tga artwork.\n",
        "  |cff00cc66NEW|r UI/Animations.lua \226\128\148 reusable effects:\n",
        "    Pulse, Glow, CountUp, Shimmer, RecordFlash, Shake.\n",
        "  |cff00cc66NEW|r Bars react live: |cffffcc00CountUp|r on DPS deltas \226\137\165 100,\n",
        "    |cff66ffffGlow|r in class color on rank-up, |cffffd166Shimmer|r\n",
        "    band sliding across the #1 bar, gold |cffff9933RecordFlash|r\n",
        "    when a bar takes #1 for the first time. Per-bar state\n",
        "    tracking keeps triggers from spamming during a streak.\n",
        "  |cffffaa00Tweak|r Settings hooks: bars.useAnimations (master),\n",
        "    bars.animOptOut.{CountUp,Glow,Shimmer,RecordFlash} for\n",
        "    per-anim opt-out. UI toggles in the Bars tab planned next.\n\n",
        "|cff66bbffv2.4.8|r\n",
        "  |cffff5555Fixed|r ADDON_ACTION_FORBIDDEN spam at every login on\n",
        "    Retail. Midnight 12.0 moved combat / unit / roster events\n",
        "    from Frame:RegisterEvent to the global EventRegistry.\n",
        "    Core and Parser now route all restricted events through\n",
        "    EventRegistry:RegisterFrameEventAndCallback().\n",
        "  |cffff5555Fixed|r COMBAT_LOG_EVENT_UNFILTERED no longer registered\n",
        "    on Retail \226\128\148 12.0 removed addon CLEU access entirely.\n",
        "    Damage data flows through C_DamageMeter exclusively.\n",
        "  |cffffaa00Tweak|r TOC Interface 120001 \226\134\146 120005, Version 2.4.3\n",
        "    \226\134\146 2.4.8 (the two were drifting apart).\n",
        "  |cffff9900Known|r Broadcaster Tools and Arena Summary still use\n",
        "    legacy RegisterEvent for spell/CLEU/PvP events. Those\n",
        "    features will hit the same restriction when activated.\n",
        "    EventRegistry migration planned for next patch.\n\n",
        "|cff66bbffv2.4.7|r\n",
        "  |cff00cc66NEW|r Snake minigame in Settings! Click to play, Arrow/WASD.\n",
        "  |cffff5555Fixed|r Snake freezing, grid clipped, click-to-play broken.\n",
        "  |cff00cc66NEW|r Snake overhaul \226\128\148 death flash + shake, +10 popups,\n",
        "    rank system (|cff1eff00Worm|r\226\134\146|cff0070ddSnake|r\226\134\146|cffa335eeSerpent|r\226\134\146|cffff8000Viper|r\226\134\146|cffff4040Python|r\226\134\146|cffe6cc80Wyrm|r),\n",
        "    speed bar, animated score, persistent stats, level-up flash.\n",
        "  |cff00cc66NEW|r |cffffcc00Broadcaster Tools|r (Retail only)\n",
        "  |cff00cc66NEW|r Action Tracker \226\128\148 scrolling cast overlay.\n",
        "  |cff00cc66NEW|r Event Tracker \226\128\148 CDs, CC, interrupts near you.\n",
        "  |cff00cc66NEW|r Arena DPS Bar \226\128\148 team damage comparison.\n",
        "  |cffffaa00Tweak|r Enable/Disable + Options buttons per tracker.\n",
        "  |cffffaa00Tweak|r Broadcaster Tools tab hidden on Classic clients.\n",
        "  |cff00cc66NEW|r Debug Console embedded in Settings Debug tab \226\128\148\n",
        "    scrollable output, toolbar (Clear/Diag/Errors/Mem/Info),\n",
        "    command input with Tab-completion + Up/Down history.\n",
        "    Live-refresh: output updates as new log entries arrive.\n",
        "    |cff89b4fa/edm console|r opens Settings on Debug tab.\n",
        "  |cff00cc66NEW|r Dedicated |cffffcc00Debug|r tab in Settings sidebar:\n",
        "    inline diagnostic, error log, system info, API checker.\n",
        "  |cffff5555Fixed|r Unicode squares in diagnostic output \226\128\148\n",
        "    replaced unsupported glyphs with ASCII text.\n",
        "  |cff00cc66NEW|r Classic debug parity \226\128\148 /edm diag, errors,\n",
        "    log, console now available on Classic/TBC/MoP/Wrath.\n",
        "  |cff00cc66NEW|r |cffffcc00Casts|r column in spell tooltip \226\128\148 see how often\n",
        "    each spell was cast. Also a dedicated Casts display mode.\n",
        "  |cffff5555Fixed|r Arena Summary wrong/missing data \226\128\148\n",
        "    CLEU restricted in 12.x arenas. Now uses C_PvP.GetScoreInfo()\n",
        "    (same API as WoW\226\128\153s scoreboard). CLEU fallback for older clients.\n",
        "  |cff00cc66NEW|r Arena match history \226\128\148 save up to 50 matches,\n",
        "    browse past matches with Prev/Next. Stores rosters, damage,\n",
        "    healing, deaths, kills, rating + rating change per player.\n",
        "  |cff00cc66NEW|r Rating change display (+/\226\136\146XX green/red).\n",
        "  |cff00cc66NEW|r Data source label (Scoreboard/Combat Log/No data).\n",
        "  |cffff5555Fixed|r Action Tracker entries vanishing after cast \226\128\148\n",
        "    entries now persist with final state (green/red) and gentle fade.\n",
        "  |cffff5555Fixed|r 'secret keys' errors in arena/PvP \226\128\148\n",
        "    SafeGUID/SafeName wrappers for tainted UnitGUID values.\n",
        "  |cff00cc66NEW|r Debug Console captures real Lua errors \226\128\148\n",
        "    hooks BugGrabber or global error handler, shows stack traces.\n",
        "  |cffff5555Fixed|r DPS/HPS bars invisible during combat \226\128\148\n",
        "    bar width used rate vs total (unit mismatch). Now uses\n",
        "    totalAmount for correct proportional fill.\n",
        "  |cffff5555Fixed|r 5 diagnostic FAIL results \226\128\148 wrong namespace\n",
        "    paths for Constants, MainFrame, Config, Graph, DetailWindow.\n\n",
        "|cff66bbffv2.4.6|r\n",
        "  |cffff5555Fixed|r ADDON_ACTION_FORBIDDEN/BLOCKED on TBC Anniv.\n",
        "    — unnamed AceEvent frame + no more SetPropagateKeyboardInput.\n",
        "  |cffff5555Fixed|r Overhealing + Threat showing no data (TBC Anniv.)\n",
        "    — root cause was blocked CLEU registration from taint.\n",
        "  |cffff5555Fixed|r DPS/HPS bars now show total + rate like other modes.\n",
        "  |cffff5555Fixed|r Fall damage crash (table index is nil) —\n",
        "    ENVIRONMENTAL_DAMAGE has no sourceGUID on TBC.\n",
        "  |cffff5555Fixed|r SetGradient crash (TBC Anniv. + Classic) —\n",
        "    auto-probe API form instead of unreliable TOC check.\n",
        "  |cffff5555Fixed|r ColorPicker crash on Classic — legacy fallback\n",
        "    for SetupColorPickerAndShow (Retail 10.2.5+ only).\n",
        "  |cffff5555Fixed|r SecretValue threat crash in PvP (Retail 12.0+).\n",
        "  |cffff5555Fixed|r ESCAPE-to-close mode menu (OnShow overwrite).\n",
        "  |cffff5555Fixed|r Database nil crash on profile.combat access.\n",
        "  |cffff5555Fixed|r C_DamageMeter session fetch crash — now pcall.\n",
        "  |cffff5555Fixed|r Duplicate 'Max Spells' slider removed.\n",
        "  |cff00cc66NEW|r Granular client detection (Vanilla/TBC/Wrath/MoP/Retail).\n",
        "  |cff00cc66NEW|r Mythic Dungeon tab hidden on non-Retail clients.\n\n",
        "|cff66bbffv2.4.5|r\n",
        "  |cffff5555Fixed|r 'Font not set' error spam on TBC Anniversary\n",
        "    and Classic — SafeSetFont verifies fonts across entire addon.\n",
        "  |cffff5555Fixed|r Settings panel text invisible on TBC/Classic.\n",
        "  |cffff5555Fixed|r Missing DPS + Enemy Dmg Taken icons on TBC —\n",
        "    replaced MoP/WotLK-only textures with Classic-safe icons.\n\n",
        "|cff66bbffv2.4.4|r\n",
        "  |cffff5555Fixed|r DPS showing '1 DPS' on first combat tick —\n",
        "    now computed from totalAmount/duration instead of API.\n",
        "  |cffff5555Fixed|r 'No spell data available' after combat —\n",
        "    tooltip now fetches spells from C_DamageMeter on hover,\n",
        "    falling back to expired session when Current is wiped.\n",
        "  |cffff5555Fixed|r Theme toggle button was a square — Unicode\n",
        "    glyphs replaced with texture-based sun/moon icons.\n",
        "  |cff00cc66NEW|r Expanded debug: |cff89b4fa/edm diag|r runs a full\n",
        "    system diagnostic. |cff89b4fa/edm errors|r shows error log.\n",
        "    |cff89b4fa/edm log [n] [cat]|r shows categorised debug log.\n",
        "  |cffffaa00Tweak|r Debug now colour-coded by category (COMBAT,\n",
        "    DATA, PVP, UI, GRAPH, PARSER). Errors captured silently\n",
        "    even with debug off — check anytime with /edm errors.\n\n",
        "|cff66bbffv2.4.3|r\n",
        "  |cffff5555Fixed|r Live combat updates — data now shows in\n",
        "    real-time during combat (PvE + PvP), not just after.\n",
        "  |cffff5555Fixed|r CLEU event tables now defined on Retail —\n",
        "    Parser_Classic's CLEU handler no longer errors on 12.0.\n",
        "  |cff00cc66NEW|r Team/Enemy toggle in toolbar — click to\n",
        "    switch between your team's data and enemy player data\n",
        "    during PvP. Shows enemy damage taken live in arena/BG.\n",
        "  |cff00cc66NEW|r Enemy Damage Taken + Avoidable Damage modes\n",
        "    now use C_DamageMeter for live arena/BG data.\n",
        "  |cffffaa00Tweak|r Default refresh rate: 0.3s (was 0.5s).\n",
        "  |cff00cc66NEW|r Settings panel redesigned: Inzoi-style light\n",
        "    translucent desktop GUI with frosted panels, coral sliders,\n",
        "    green toggles, white cards. All features preserved.\n",
        "  |cff00cc66NEW|r Dark / Light mode toggle for settings.\n",
        "    Click sun/moon icon in title bar to switch themes.\n",
        "    Saved per profile. 40+ palette variables unified.\n",
        "  |cffff5555Fixed|r SecretValue taint crash in PvP arenas —\n",
        "    FormatTime, FormatPercent, Graph and Database duration\n",
        "    now strip SecretValue wrappers before comparisons.\n",
        "  |cffff5555Fixed|r DPS/HPS showing too many decimals (e.g.\n",
        "    628.857... instead of 629) — values under 1K now\n",
        "    formatted properly via Utils.FormatNumber.\n\n",
        "|cff66bbffv2.4.2|r\n",
        "  |cffff5555Fixed|r Bars not displaying during arena/BG combat.\n",
        "    Server combat detection ticker polls C_DamageMeter every\n",
        "    frame to detect server-side combat state.\n",
        "  |cffff5555Fixed|r DPS/HPS modes now use correct Blizzard enum\n",
        "    types (Dps/Hps) for proper C_DamageMeter sort order.\n",
        "  |cffff5555Fixed|r Secret bar rendering uses StatusBar interpolation\n",
        "    and Ambiguate for arena names.\n",
        "  |cff00cc66NEW|r Parser_Retail.lua now active on Retail — better\n",
        "    arena/BG GUID tracking replaces Classic CLEU parser.\n",
        "  |cffffaa00Tweak|r Status bar shows total via AbbreviateNumbers\n",
        "    during PvP combat instead of just player count.\n\n",
        "|cff66bbffv2.4.1|r\n",
        "  |cff00cc66NEW|r Full PvP support for arenas and battlegrounds\n",
        "    on WoW 12.0+ Retail. CLEU parser is now SecretValue-aware,\n",
        "    smart post-combat sync waits for server to drop restrictions\n",
        "    before syncing C_DamageMeter data.\n",
        "  |cff00cc66NEW|r specIconID GUID cache for PvP tooltip resolution\n",
        "    when sourceGUID is a SecretValue.\n",
        "  |cff00cc66NEW|r Nameplate-based GUID tracking in battlegrounds\n",
        "    for opponent damage/healing attribution.\n",
        "  |cffff5555Fixed|r CLEU taint errors in arena/BG — amounts and\n",
        "    spell names from CombatLogGetCurrentEventInfo are now checked\n",
        "    with safeNum/safeStr before use.\n",
        "  |cffff5555Fixed|r Post-combat data loss in PvP — sync now polls\n",
        "    until SecretValues resolve instead of using a fixed 1s delay.\n\n",
        "|cff66bbffv2.4.0|r\n",
        "  |cffff5555Fixed|r Threat module SecretValue taint on retail —\n",
        "    actor.threat could carry a SecretValue from a prior frame\n",
        "    because CoerceNum had `if type(v) == \"number\" then return v end`\n",
        "    which short-circuits SecretValue numbers (they ARE typed as\n",
        "    number). CoerceNum now always washes through string.format\n",
        "    + tonumber and bails to nil if `issecretvalue(v)` is true.\n",
        "    ClearThreat now unconditionally resets (was conditional on\n",
        "    `actor.threat > 0` which tainted on stored SecretValue).\n",
        "    Threat:Update re-coerces at the assignment boundary as\n",
        "    defence-in-depth, and MainFrame's threat-bar compare is\n",
        "    pcall-guarded so any sneaking taint can't propagate to the\n",
        "    full bar render. Resolves the\n",
        "    \"attempt to compare field 'threat' (a secret number value)\"\n",
        "    error spam in retail dungeons / raids.\n",
        "  |cff00cc66NEW|r Window-group lock icon: small chain-link button\n",
        "    sits at the bottom-right of each meter window, well above\n",
        "    the footer/status bar so it never overlaps. Draggable inside\n",
        "    the window (left-click + drag) and fades to invisible while\n",
        "    the cursor hovers the meter, so it doesn't get in the way of\n",
        "    clicking bars. Clamped to the frame so it can't end up\n",
        "    outside the visible area. Position persists per character.\n",
        "  |cffffaa00Tweak|r Snap distance bumped to 22px for a more\n",
        "    magnetic feel when sliding two meter windows close together.\n\n",
        "|cff66bbffv2.3.9|r\n",
        "  |cffff5555Fixed|r ROOT CAUSE of empty arena bars/details: same\n",
        "    Current\226\134\146Expired fallback was missing in SyncFromDamageMeter.\n",
        "    /edm dbg confirmed: Current=0 sources but Expired/N=6 sources\n",
        "    with proper plain GUIDs after combat. SyncSpellBreakdown had\n",
        "    the fallback (so abilities populated) but the top-level damage\n",
        "    aggregation didn't, so segment.actors[*].damage stayed 0\n",
        "    \226\134\146 bars stayed empty \226\134\146 detail showed nothing. Now both use\n",
        "    a shared FetchSession helper that tries Current then Expired.\n",
        "  |cff00cc66NEW|r |cff89b4fa/edm dbg [name]|r diagnostic command \226\128\148\n",
        "    prints the live state of segment.actors + the latest Blizzard\n",
        "    sessionId + what GetCombatSessionFromType / *FromID actually\n",
        "    return RIGHT NOW for each combat source. Use it to diagnose\n",
        "    \"No damage data\" issues: run after combat then paste output.\n",
        "  |cffff5555Fixed|r DetailWindow \"No damage data\" in arenas \226\128\148\n",
        "    final iteration. Reworked the parser path: parser\n",
        "    falls back from Current session (TYPE) to expired (ID) when\n",
        "    Current returns empty, because Blizzard wipes the \"Current\"\n",
        "    session almost immediately after PLAYER_REGEN_ENABLED. We now\n",
        "    do the same:\n",
        "      \194\183 SyncSpellBreakdown helpers (FetchSession / FetchSourceSpells)\n",
        "        try Current first then fall back to expired session via\n",
        "        Core.latestBlzSessionId (tracked from DAMAGE_METER_SESSION_UPDATED)\n",
        "      \194\183 DetailWindow:CallSpellAPI does the same fall-through chain:\n",
        "        the user-facing path that GetSpellsFromAPI uses\n",
        "      \194\183 cachedSpells from UpdateBarsFromDamageMeter still mirror\n",
        "        into bar.actorData.abilities so a click during combat is\n",
        "        already covered (last fix)\n",
        "    Also dropped the plainGUID gate on the live spell-cache call\n",
        "    so arena opponents (whose name is a SecretValue) no longer get\n",
        "    skipped during combat.\n",
        "  |cffff5555Fixed|r DetailWindow \"No damage data\" in arenas \226\128\148\n",
        "    THE actual root cause this time, not just the post-combat\n",
        "    edge case:\n",
        "      \194\183 Spell-cache API call no longer gated on plainGUID; falls\n",
        "        back to the source's SecretValue GUID. Arena opponents\n",
        "        whose name is a SecretValue had plainGUID=nil and we\n",
        "        skipped caching entirely \226\128\148 hence the empty breakdown.\n",
        "      \194\183 cachedSpells is now mirrored into bar.actorData.abilities\n",
        "        keyed by spellID, so clicking a bar mid-combat already has\n",
        "        the per-spell map populated when DetailWindow:Show runs.\n",
        "      \194\183 DetailWindow:Show name-falls-back through segment.actors\n",
        "        when the synthesized in-combat actor has empty abilities,\n",
        "        finding the entry SyncSpellBreakdown filled.\n",
        "  |cffff5555Fixed|r DetailWindow \"No damage data\" after combat \226\128\148\n",
        "    addresses the lingering tidgey/user_myc0mwa bug. Now mirrors\n",
        "    the correct approach end-to-end:\n",
        "      \194\183 immediate per-spell snapshot at PLAYER_REGEN_ENABLED\n",
        "        (was only doing the +1s delayed one — sometimes too late)\n",
        "      \194\183 periodic snapshot every ~5s during combat in OnUpdateTimer\n",
        "      \194\183 on-demand snapshot in DetailWindow:Show as a final fallback\n",
        "    so clicking a player at any moment surfaces breakdown data,\n",
        "    not \"No damage data\".\n",
        "  |cffff5555Fixed|r Threat module SecretValue taint loop \226\128\148 the\n",
        "    isTanking boolean is now consumed by select(2, ...) inside\n",
        "    a pcall, so it never enters Lua-readable space. The four\n",
        "    numeric returns are coerced through tostring/tonumber. The\n",
        "    MainFrame `actor.threatIsTank and 99` test is now `_isTank ==\n",
        "    true` after explicit boolean coercion. Should resolve the\n",
        "    Windrunner Spire / Seat of the Triumvirate / Ritual side\n",
        "    error reported by ursiDEE / MrPapaBear.\n",
        "  |cff00cc66NEW|r Mythic Dungeon tab \226\128\148 M+ panel:\n",
        "    DPS denominator (combat-time vs run-time), boss-pull segment\n",
        "    handling, trash merge, end-of-run summary panel + auto-close.\n",
        "  |cff00cc66NEW|r Broadcaster Tools tab \226\128\148 streamer overlay toggles\n",
        "    (Action Tracker, Event Tracker, Arena DPS Bar) plus the\n",
        "    general broadcast options: Suppress Alerts, 60 Updates/sec,\n",
        "    Quick Player Info Detection, Disable Mythic+ Stuff/Chart,\n",
        "    Clear Cache Regularly, Hide Yellow Helptips.\n",
        "  |cffffaa00Removed|r Sounds tab + Core/Sounds.lua \226\128\148 replaced by\n",
        "    the two tabs above. Saved sound preferences are no longer\n",
        "    read; profile.sounds will sit unused in the SV but won't be\n",
        "    referenced anywhere.\n",
        "  |cff00cc66NEW|r Mode Picker \226\128\148 3-column grid with\n",
        "    Damage / Healing / Other columns, Blizzard spell icons,\n",
        "    violet\226\134\146blue hover gradient and active-mode left stripe.\n",
        "    Adds Avoidable Damage (env + external sources) and Potions\n",
        "    (curated TWW/DF/SL/BFA/Legion/MoP/Cata/Wrath/TBC/Vanilla IDs).\n",
        "  |cff00cc66NEW|r Language Selector \226\128\148 new \"Language\" Settings tab.\n",
        "    Choose addon language independently from your client locale\n",
        "    (Auto / enUS / deDE / esES / itIT / ruRU / zhTW). Locales now\n",
        "    register into a shared registry; _Apply.lua merges the chosen\n",
        "    overlay onto the English base at load. Settings panel sidebar\n",
        "    tabs and section headers are now wired through L(\"...\") so\n",
        "    they actually translate; deDE ships with full German strings.\n",
        "    Comprehensive L(\"...\") wrapping of every user-visible string\n",
        "    across MainFrame, ArenaSummary, DeathRecap, DetailWindow,\n",
        "    Tooltip, Graph, WindowGroup, Core slash output and Config\n",
        "    section + row labels (helpers auto-translate row labels now).\n",
        "    All six locales (enUS / deDE / esES / itIT / ruRU / zhTW)\n",
        "    now ship full overlays (~270 strings each); the Profiles tab\n",
        "    is fully translated including Switch/Create/Copy/Delete\n",
        "    sub-sections and the Reset/Reload static popups.\n",
        "  |cffff5555Fixed|r Language preference is now actually applied at\n",
        "    load: Core_*.lua calls EpicDamageMeter_ApplyLocale after DB\n",
        "    init (Apply.lua ran too early before SVs existed).\n",
        "  |cff00cc66NEW|r Sound cues \226\128\148 new Core/Sounds.lua module hooks\n",
        "    combat start/end, new personal-best DPS, and data reset to\n",
        "    Blizzard built-in FileDataIDs (no bundled audio needed).\n",
        "    Drop your own OGG into Sounds\\ to override per event, or\n",
        "    point at a LibSharedMedia entry. Now lives in its own |cff89b4faSounds|r\n",
        "    sidebar tab with Master + per-event toggles, Use-Custom-Files\n",
        "    flag, and four \xE2\x96\xB6 preview buttons.\n",
        "  |cff00cc66NEW|r Locale-aware font picker (Locales\\_FontMap.lua)\n",
        "    \226\128\148 fixes box-glyphs when running ruRU / zhTW addon-locale\n",
        "    on a Western WoW client. Probes for FRIZQT___CYR.TTF /\n",
        "    ARKai_T.TTF / ARHei.TTF on disk and uses them when found.\n",
        "    Drop your own pan-Unicode TTF at |cff89b4faFonts\\addon.ttf|r in\n",
        "    the addon folder to override every locale at once.\n",
        "  |cff00cc66NEW|r Setup Wizard fully localized \226\128\148 every step title,\n",
        "    section header, toggle label and description goes through L().\n",
        "    All six locales ship complete overlays (~120 wizard keys each).\n",
        "  |cff00cc66NEW|r Sound picker per event \226\128\148 the Sounds tab now has\n",
        "    a sub-section per event (Combat Start / Combat End / New\n",
        "    Record / Reset) with a dropdown of 20 curated WoW built-in\n",
        "    sounds (Raid Warning, Map Ping, Bnet Toast, Level Up,\n",
        "    Achievement, Mail Received, etc.). Picking a sound auto-\n",
        "    previews; per-event Play button replays the saved choice.\n",
        "  |cffff5555Fixed|r Detail window \"No damage data\" after combat\n",
        "    ends in arenas/BGs. Core/Core_Retail.lua now snapshots the\n",
        "    per-spell breakdown (damage, healing, damageTaken, absorbs,\n",
        "    interrupts, dispels) into actor.abilities at combat-end+1s,\n",
        "    so the DetailWindow's actor.abilities fallback has data even\n",
        "    after C_DamageMeter has wiped its current session. Mirrors\n",
        "    an approach of detaching combat data from the live API.\n",
        "  |cffff5555Fixed|r Window-group lock pin redesigned again \226\128\148 now\n",
        "    a bright amber 24x22 button at the LEFT of the title bar,\n",
        "    impossible to miss. Auto-refreshes after every snap, not just\n",
        "    on attach. Title text shifted right by 24px to make room.\n",
        "  |cffff5555Fixed|r Sound picker labels now match the actual sounds.\n",
        "    Curated 17 confirmed-stable SoundKitIDs (Raid Warning, Ready\n",
        "    Check, Map Ping, Quest Complete, Level Up, Achievement, Mail\n",
        "    Received, Murloc Aggro, etc.). Replaced the older mixed list\n",
        "    that combined SoundKitIDs with high-range FileDataIDs whose\n",
        "    labels didn't match what played.\n",
        "  |cffff5555Fixed|r \"chunk has too many syntax levels\" parser\n",
        "    error \226\128\148 the in-game changelog block had grown to >200 levels\n",
        "    of nested string concatenation. Switched to table.concat which\n",
        "    has no nesting depth.\n",
        "  |cffff5555Fixed|r Window-group lock pin redesigned: removed the\n",
        "    chunky bottom-left pill, replaced with a small\n",
        "    title-bar icon that sits next to the New-Window button and\n",
        "    is only visible when the window actually belongs to a group.\n",
        "  |cffff5555Fixed|r Dropdown helper stored display text instead of\n",
        "    the key for dict-style options with numeric keys (broke the\n",
        "    sound picker; uses isArray flag now).\n",
        "  |cffff5555Fixed|r Tofu-box glyphs across the addon UI:\n",
        "    \194\183 Section header collapse arrow now ASCII +/- (was U+2212).\n",
        "    \194\183 Sound preview button now \">\" (was U+25B6).\n",
        "    \194\183 Window-group pin now uses Blizzard LockButton-Locked-Up\n",
        "      texture instead of the U+26B2 \xE2\x9A\xB2 glyph.\n",
        "  |cffff5555Fixed|r Settings rows could overflow the value column\n",
        "    on long translated labels. Slider/Toggle/Dropdown/Color labels\n",
        "    now have a right anchor and SetWordWrap(false) so they\n",
        "    truncate cleanly instead of running into the controls.\n",
        "  |cffff5555Fixed|r Tracker title text and bar value text could bleed\n",
        "    into adjacent UI; both now have hard right edges + word-wrap\n",
        "    off. Mode button widened to 130px for long mode names.\n",
        "  |cffff5555Fixed|r Stale window-group snap edges from previous\n",
        "    sessions are pruned at WG:Initialize, so the lock pill no\n",
        "    longer sticks around on a window with no living peers.\n",
        "  |cffff5555Fixed|r Mode picker icons for Damage Done and Enemy\n",
        "    Damage Taken (broken texture paths replaced).\n",
        "  |cff00cc66NEW|r Window Groups \226\128\148 drag windows within ~14 px\n",
        "    of each other and they snap into a group that moves\n",
        "    together. Chain-link pill top-right detaches the window;\n",
        "    Shift-Click dissolves the whole group. Snap state survives\n",
        "    reload.\n",
        "  |cff00cc66NEW|r Death Recap overlay \226\128\148 styled panel replaces\n",
        "    Blizzard's recap, 5 gradient-pill rows with spell icon,\n",
        "    time delta, crit=gold / normal=red damage, class-colored\n",
        "    source + HP%. /edm dr to preview.\n",
        "  |cff00cc66NEW|r Arena Summary \226\128\148 on match complete, two-column\n",
        "    scoreboard (your team vs enemy) with DMG + DPS, HPS,\n",
        "    deaths / interrupts / dispels, plus VICTORY/DEFEAT badge\n",
        "    and team totals. /edm arena to preview.\n",
        "  |cff00cc66NEW|r Threat mode \226\128\148 Tiny-Threat-style, color-coded status,\n",
        "    scaled aggro%, auto-picks boss/target/focus/mouseover\n",
        "  |cffff5555Fixed|r Overkill damage inflating totals (effective damage only)\n",
        "  |cffff5555Fixed|r PvP data wiped when leaving arena/battleground\n",
        "  |cffff5555Fixed|r Meter disappearing after PvP combat ends\n",
        "  |cffff5555Fixed|r Threat module SecretValue crash on Retail 12.0\n",
        "  |cffff5555Fixed|r Threat isTanking SecretValue taint on new-patch\n",
        "    raids/instances (Windrunner Spire etc.) \226\128\148 all WoW API\n",
        "    booleans now pcall-guarded + tostring-coerced\n",
        "  |cffff5555Fixed|r Detail window \"No damage data\" on arena/BG\n",
        "    opponents \226\128\148 pass GUID through directly (no\n",
        "    more SecretValue rejection) + arena1-5 / nameplate fallback\n",
        "  |cffffcc33Redesign|r Settings panel \226\128\148 full visual overhaul:\n",
        "    \194\183 premium header: violet\226\134\146blue top accent line,\n",
        "      emblem logo (gradient square with E glyph) + wordmark\n",
        "    \194\183 Setup Wizard button: violet\226\134\146blue gradient pill with\n",
        "      halo glow on hover, sparkle dots, white icon+label\n",
        "    \194\183 card-style section headers with violet-blue pill accents\n",
        "    \194\183 flat rows with hairline dividers (no more alt stripes)\n",
        "    \194\183 custom slider track with accent-to-violet fill gradient\n",
        "    \194\183 pill dropdowns with accent stripe + hover glow\n",
        "    \194\183 prominent sidebar active state: violet\226\134\146blue gradient\n",
        "      fill + top sheen + outer halo glow + left accent pill\n",
        "    \194\183 Reset / Reload pill buttons \226\128\148 same gradient pill style\n",
        "      as Setup Wizard (red halo / green halo on hover)\n",
        "    \194\183 Toggles: gradient fill + outer halo when enabled\n",
        "    \194\183 Dropdowns: gradient fill, top sheen, halo on hover,\n",
        "      violet\226\134\146blue accent stripe; menu has accent top line\n",
        "    \194\183 Sidebar + content area have subtle violet washes\n",
        "    \194\183 wider panel (860x640) and sidebar (180px)\n",
        "  |cffffcc33Redesign|r Setup Wizard \226\128\148 same premium language:\n",
        "    \194\183 header matches settings: emblem + wordmark + breadcrumb,\n",
        "      rainbow top line, accent-gradient bottom separator\n",
        "    \194\183 Skip button is now a dark pill with red halo on hover\n",
        "    \194\183 progress bar: violet wash, 8px dots, white active dot,\n",
        "      violet\226\134\146blue gradient track fills as you advance\n",
        "    \194\183 Back / Next are full gradient pill buttons with halo,\n",
        "      sheen, and outlined label (primary violet\226\134\146blue)\n",
        "    \194\183 selection cards: halo glow + left violet\226\134\146blue stripe\n",
        "      when selected, accent-border hover when not\n",
        "    \194\183 wizard toggles match settings toggles exactly (gradient\n",
        "      fill + halo when ON, hairline row divider, hover wash)\n",
        "    \194\183 content area is now scrollable (mouse wheel) \226\128\148 fixes\n",
        "      Behavior step overflowing onto Back / Next buttons\n",
        "  Code cleanup \226\128\148 removed AI-generated comment patterns\n\n",
        "|cff66bbffv2.3.8|r\n",
        "  |cff00cc66NEW|r Hide in Combat mode \226\128\148 opposite of auto-hide OOC\n",
        "  |cff00cc66NEW|r Combat Alpha \226\128\148 separate in-combat / out-of-combat opacity\n",
        "  |cff00cc66NEW|r Enemy Damage Taken mode \226\128\148 per-enemy breakdown with\n",
        "    player tooltip (who dealt how much to each target)\n",
        "  |cffff5555Fixed|r Pet damage not merging on MoP/Classic/TBC (wrong config path)\n",
        "  |cffff5555Fixed|r Class/spec icons not showing on bars (fileDataID lookup)\n",
        "  |cffff5555Fixed|r Segments not separating between fights (configurable gap)\n",
        "  |cffff5555Fixed|r Combat Behavior changes now apply immediately\n",
        "  |cffff5555Fixed|r All dropdowns not saving selections (critical setter bug)\n",
        "  |cffff5555Fixed|r Visibility features missing on MoP/TBC/Classic Era\n",
        "  |cff00cc66NEW|r Setup Wizard — 7-step first-run guide with live preview\n",
        "  |cff00cc66NEW|r Per-skin unique bar effects — each theme now has its own\n",
        "    overlays, accents, inner glow, spark, animation easing, hover style\n",
        "  |cff00cc66NEW|r Per-skin bar layout — icon shape (square/round/hidden),\n",
        "    value position (right/overlay/stacked), rank style (number/dot/hidden),\n",
        "    background style and gradient direction per skin\n",
        "  Effects 2-3\195\151 stronger \226\128\148 overlays, accents, glow, spark now clearly visible\n",
        "  Accent lines widened (2px top/bottom, 3px left)\n",
        "  More layout variety: stacked text, overlay values on more skins\n",
        "  |cffff5555Fixed|r Name vanishing on ElvUI/Minimal/Shadow/Toxic skins\n",
        "  |cffff5555Fixed|r Name text right-aligned on some skins\n",
        "  Removed stacked text layout (caused overlap on short bars)\n",
        "  |cffff5555Fixed|r Profile settings lost on every login/reload (AceDB defaults\n",
        "    unconditionally overwrote saved values — now only fills missing keys)\n",
        "  |cffffaa00Fixed|r SecretValue taint crash spam in Parser_Classic\n",
        "  |cffffaa00Fixed|r setValue=nil crash on Minimap Icon toggle (Retail)\n",
        "  Removed redundant \"Enable Addon\" toggle from Settings\n",
        "  |cffffaa00Fixed|r /edm slash command not working on Retail (added fallback)\n",
        "  Login hint now correctly points to /edm config for settings\n",
        "  Font filter: only fonts with Cyrillic + special char (äöüéè) support\n",
        "  Settings panel redesign — bigger headers, more breathing room\n",
        "  Section titles now mixed-case 12pt outlined (was 9pt uppercase)\n",
        "  Title bar redesigned: 42px, accent glow line, logo dot, subtitle\n",
        "  Sidebar nav: bigger tabs (42px), animated hover, glow on selected\n",
        "  Reset/Reload buttons polished with gradient hover\n",
        "  Wider panel (820x620) for better content density\n",
        "  Universal row hover highlight on every row\n",
        "  Subtle blue left-edge accent ties section rows together\n",
        "  Color swatches and dropdowns glow with accent on hover\n",
        "  Larger toggle switches and color swatches\n",
        "  Outlined slider value labels for better visibility\n\n",
        "|cff999999v2.2|r\n",
        "  Simplified profile UI (clean dropdowns)\n",
        "  Profiles save/restore position, size, mode per window\n",
        "  Fixed \"Profile not found\" error\n",
        "  Font changes now prompt UI reload (required by WoW)\n",
        "  Font validation: only working fonts shown in dropdown\n",
        "  Runtime font discovery (WoW 12.0+ compatible)\n",
        "  Fixed names not showing (dirty-check bug)\n",
        "  Fixed realm names showing on bars\n",
        "  Fixed special characters in names\n",
        "  NickTag nickname support\n",
        "  Merge Pet Damage: Classic toggle, Retail always on\n",
        "  Fixed damage disappearing after combat ends\n",
        "  Graph v3: premium visual redesign\n",
        "  Graph/timeline buffer batch trim (performance)\n",
        "  Profile errors now show popup dialogs\n",
        "  Removed debug prints from production code\n",
        "  DetailWindow API calls wrapped in pcall\n",
        "  Font test FontString reused (no more leaks)\n",
        "  Event registration with error logging\n",
        "  Database nil guards for stability\n",
        "  WotLK Reforged support (Interface 30800)\n\n",
        "|cff999999v2.1|r\n",
        "  Fixed window size not applying on login\n",
        "  pcall font protection\n\n",
        "|cff999999v2.0|r\n",
        "  Unified addon: Retail, Classic, TBC, MoP\n",
        "  Retail WoW 12.0: C_DamageMeter API + Secret Values\n",
        "  Real-time combat data on Retail\n",
        "  Detail window, tooltips, segment selector\n",
        "  Modern settings panel redesign\n\n",
        "|cff999999v1.1.0|r\n",
        "  Multi-client support, performance optimizations\n\n",
        "|cff999999v1.0.0|r\n",
        "  Initial release",
    }, ""))

    y = y + 700

    local verText = panel.scrollChild:CreateFontString(nil, "OVERLAY")
    SF(verText, FONT, 9, "")
    verText:SetPoint("TOPLEFT", panel.scrollChild, "TOPLEFT", 18, -y)
    verText:SetTextColor(unpack(TEXT_DIM))
    verText:SetText("EpicDamageMeter v" .. (C and C.VERSION or "?") .. "  |  Built for the WoW community by JugoBetrugoTV")

    y = y + 30
    panel.scrollChild:SetHeight(y + 20)
end

function Config:ShowQuickPanel()
    if not self.quickPanel then
        self:CreateQuickPanel()
    end
    if self.quickPanel:IsShown() then
        self.quickPanel:Hide()
    else
        _validatedFonts = nil  -- pick up newly installed fonts
        self.quickPanel:Show()
    end
end

--- Setup Wizard ---
local WIZ_W = 680
local WIZ_H = 560
local WIZ_STEPS = 8  -- Welcome, Theme, Font, Display, Layout, Colors, Behavior, Done
-- Stored as English keys; resolved through L() at render time so language
-- switches reflow the breadcrumb without /reload.
local WIZ_STEP_LABELS = {"Welcome", "Theme", "Font", "Display", "Layout", "Colors", "Behavior", "Done"}

function Config:CreateSetupWizard()
    if self.wizardFrame then return end

    local p = EDM.db.profile

    -- ── Backdrop overlay ──────────────────────────────────────
    local overlay = CreateFrame("Frame", "EDMSetupOverlay", UIParent)
    overlay:SetAllPoints()
    overlay:SetFrameStrata("FULLSCREEN_DIALOG")
    overlay:SetFrameLevel(200)
    overlay.bg = overlay:CreateTexture(nil, "BACKGROUND")
    overlay.bg:SetAllPoints()
    overlay.bg:SetColorTexture(0, 0, 0, 0.65)
    overlay:EnableMouse(true)
    self.wizardOverlay = overlay

    -- ── Main wizard frame ─────────────────────────────────────
    local wiz = CreateFrame("Frame", "EDMSetupWizard", overlay, "BackdropTemplate")
    wiz:SetSize(WIZ_W, WIZ_H)
    wiz:SetPoint("CENTER", 0, 20)
    wiz:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    wiz:SetBackdropColor(BG_DARK[1], BG_DARK[2], BG_DARK[3], 0.82)
    wiz:SetBackdropBorderColor(unpack(BORDER_MAIN))
    wiz:SetMovable(true)
    wiz:EnableMouse(true)
    wiz:RegisterForDrag("LeftButton")
    wiz:SetScript("OnDragStart", wiz.StartMoving)
    wiz:SetScript("OnDragStop", wiz.StopMovingOrSizing)
    self.wizardFrame = wiz

    -- ── Clean iOS title bar (52px) ────────────────────────────
    local titleBar = CreateFrame("Frame", nil, wiz)
    titleBar:SetHeight(52)
    titleBar:SetPoint("TOPLEFT", 1, -1)
    titleBar:SetPoint("TOPRIGHT", -1, -1)

    titleBar.bg = titleBar:CreateTexture(nil, "BACKGROUND")
    titleBar.bg:SetAllPoints()
    titleBar.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    titleBar.bg:SetVertexColor(unpack(TITLEBAR_BG))

    -- Bottom separator
    local titleSep = titleBar:CreateTexture(nil, "OVERLAY")
    titleSep:SetHeight(1)
    titleSep:SetPoint("BOTTOMLEFT", 0, 0)
    titleSep:SetPoint("BOTTOMRIGHT", 0, 0)
    titleSep:SetTexture("Interface\\Buttons\\WHITE8X8")
    titleSep:SetVertexColor(unpack(DIVIDER))

    -- Brand emblem, same artwork as the settings header
    local logo = CreateFrame("Frame", nil, titleBar)
    logo:SetSize(28, 28)
    logo:SetPoint("LEFT", 16, 0)
    logo.art = logo:CreateTexture(nil, "ARTWORK")
    logo.art:SetAllPoints()
    logo.art:SetTexture("Interface\\AddOns\\EpicDamageMeter\\Textures\\logo_128")

    local title = titleBar:CreateFontString(nil, "OVERLAY")
    SF(title, FONT, 14, "")
    title:SetPoint("LEFT", logo, "RIGHT", 12, 1)
    title:SetTextColor(unpack(TEXT_PRIMARY))
    title:SetShadowOffset(0, 0)
    title:SetShadowColor(0, 0, 0, 0)
    wiz.title = title

    local crumb = titleBar:CreateFontString(nil, "OVERLAY")
    SF(crumb, FONT, 12, "")
    crumb:SetPoint("LEFT", title, "RIGHT", 8, 0)
    crumb:SetText("|")
    crumb:SetTextColor(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 0.60)

    local subtitle = titleBar:CreateFontString(nil, "OVERLAY")
    SF(subtitle, FONT, 10, "")
    subtitle:SetPoint("LEFT", crumb, "RIGHT", 8, 0)
    subtitle:SetTextColor(unpack(TEXT_SECONDARY))
    wiz.subtitle = subtitle

    -- Clean Skip button
    local btnSkip = CreateFrame("Button", nil, titleBar, "BackdropTemplate")
    btnSkip:SetSize(64, 26)
    btnSkip:SetPoint("RIGHT", titleBar, "RIGHT", -14, 0)
    btnSkip:SetBackdrop({edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
    btnSkip:SetBackdropBorderColor(0.82, 0.72, 0.74, 0.60)

    btnSkip.fill = btnSkip:CreateTexture(nil, "BACKGROUND")
    btnSkip.fill:SetPoint("TOPLEFT", 1, -1)
    btnSkip.fill:SetPoint("BOTTOMRIGHT", -1, 1)
    btnSkip.fill:SetTexture("Interface\\Buttons\\WHITE8X8")
    btnSkip.fill:SetVertexColor(0.94, 0.90, 0.91, 0.50)

    btnSkip.label = btnSkip:CreateFontString(nil, "OVERLAY")
    SF(btnSkip.label, FONT, 9, "")
    btnSkip.label:SetPoint("CENTER")
    btnSkip.label:SetText(L("SKIP"))
    btnSkip.label:SetTextColor(0.72, 0.38, 0.42, 1)

    btnSkip:SetScript("OnEnter", function(self)
        self:SetBackdropBorderColor(0.85, 0.36, 0.40, 0.75)
        self.fill:SetVertexColor(0.90, 0.84, 0.86, 0.65)
        self.label:SetTextColor(0.80, 0.28, 0.32, 1)
    end)
    btnSkip:SetScript("OnLeave", function(self)
        self:SetBackdropBorderColor(0.82, 0.72, 0.74, 0.45)
        self.fill:SetVertexColor(0.94, 0.90, 0.91, 0.50)
        self.label:SetTextColor(0.72, 0.38, 0.42, 1)
    end)
    wiz.btnSkip = btnSkip

    -- ── Step progress bar (below title bar) ───────────────────
    local progressBar = CreateFrame("Frame", nil, wiz)
    progressBar:SetHeight(30)
    progressBar:SetPoint("TOPLEFT", 1, -53)
    progressBar:SetPoint("TOPRIGHT", -1, -53)
    progressBar.bg = progressBar:CreateTexture(nil, "BACKGROUND")
    progressBar.bg:SetAllPoints()
    progressBar.bg:SetColorTexture(BG_SIDEBAR[1], BG_SIDEBAR[2], BG_SIDEBAR[3], 0.75)

    local progDivider = progressBar:CreateTexture(nil, "OVERLAY")
    progDivider:SetHeight(1)
    progDivider:SetPoint("BOTTOMLEFT", 0, 0)
    progDivider:SetPoint("BOTTOMRIGHT", 0, 0)
    progDivider:SetTexture("Interface\\Buttons\\WHITE8X8")
    progDivider:SetVertexColor(unpack(DIVIDER_MED))

    local stepLabels = {}
    local stepDots = {}
    local stepW = WIZ_W / WIZ_STEPS
    for i = 1, WIZ_STEPS do
        local dot = progressBar:CreateTexture(nil, "OVERLAY")
        dot:SetSize(8, 8)
        dot:SetPoint("CENTER", progressBar, "LEFT", (i - 0.5) * stepW, 4)
        dot:SetColorTexture(0.74, 0.75, 0.78, 0.55)
        stepDots[i] = dot

        local lbl = progressBar:CreateFontString(nil, "OVERLAY")
        SF(lbl, FONT, 8, "")
        lbl:SetPoint("TOP", dot, "BOTTOM", 0, -3)
        lbl:SetTextColor(unpack(TEXT_DIM))
        lbl:SetText(L(WIZ_STEP_LABELS[i]))
        stepLabels[i] = lbl
    end
    local progressTrack = progressBar:CreateTexture(nil, "ARTWORK")
    progressTrack:SetHeight(2)
    progressTrack:SetPoint("LEFT", stepDots[1], "CENTER", 0, 4)
    progressTrack:SetPoint("RIGHT", stepDots[WIZ_STEPS], "CENTER", 0, 4)
    progressTrack:SetColorTexture(0.74, 0.75, 0.78, 0.55)

    -- Clean accent fill for progress
    local progressFill = progressBar:CreateTexture(nil, "OVERLAY", nil, 1)
    progressFill:SetHeight(2)
    progressFill:SetPoint("LEFT", stepDots[1], "CENTER", 0, 4)
    progressFill:SetTexture("Interface\\Buttons\\WHITE8X8")
    progressFill:SetVertexColor(ACCENT.r, ACCENT.g, ACCENT.b, 1)
    wiz.progressFill = progressFill

    wiz.stepDots = stepDots
    wiz.stepLabels = stepLabels

    -- ── Content area (scrollable) ─────────────────────────────
    local scroll = CreateFrame("ScrollFrame", nil, wiz)
    scroll:SetPoint("TOPLEFT", 28, -92)
    scroll:SetPoint("BOTTOMRIGHT", -28, 62)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local cur = self:GetVerticalScroll()
        local max = self:GetVerticalScrollRange()
        local new = cur - delta * 30
        if new < 0 then new = 0 elseif new > max then new = max end
        self:SetVerticalScroll(new)
    end)

    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIZ_W - 56, 1200)
    scroll:SetScrollChild(content)
    wiz.content = content
    wiz.contentScroll = scroll

    -- ── Navigation buttons (bottom bar) ───────────────────────
    local bottomBar = CreateFrame("Frame", nil, wiz, "BackdropTemplate")
    bottomBar:SetHeight(54)
    bottomBar:SetPoint("BOTTOMLEFT", 1, 1)
    bottomBar:SetPoint("BOTTOMRIGHT", -1, 1)
    bottomBar:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8"})
    bottomBar:SetBackdropColor(BG_SIDEBAR[1], BG_SIDEBAR[2], BG_SIDEBAR[3], 0.75)

    -- Top divider
    local botDivider = bottomBar:CreateTexture(nil, "OVERLAY")
    botDivider:SetHeight(1)
    botDivider:SetPoint("TOPLEFT", 0, 0)
    botDivider:SetPoint("TOPRIGHT", 0, 0)
    botDivider:SetTexture("Interface\\Buttons\\WHITE8X8")
    botDivider:SetVertexColor(unpack(DIVIDER_MED))

    -- Clean iOS-style nav buttons
    local function MakeNavBtn(text, w, h, isPrimary)
        local btn = CreateFrame("Button", nil, bottomBar, "BackdropTemplate")
        btn:SetSize(w, h)
        btn:SetBackdrop({edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})

        btn.fill = btn:CreateTexture(nil, "BACKGROUND")
        btn.fill:SetPoint("TOPLEFT", 1, -1)
        btn.fill:SetPoint("BOTTOMRIGHT", -1, 1)
        btn.fill:SetTexture("Interface\\Buttons\\WHITE8X8")

        btn.label = btn:CreateFontString(nil, "OVERLAY")
        SF(btn.label, FONT, 12, "")
        btn.label:SetPoint("CENTER")
        btn.label:SetText(text)
        btn.label:SetShadowOffset(0, 0)
        btn.label:SetShadowColor(0, 0, 0, 0)

        btn._isPrimary = isPrimary
        local function ApplyIdle(s)
            if s._isPrimary then
                s:SetBackdropBorderColor(ACCENT.r, ACCENT.g, ACCENT.b, 0.45)
                s.fill:SetVertexColor(ACCENT.r, ACCENT.g, ACCENT.b, 0.80)
                s.label:SetTextColor(1, 1, 1, 1)
            else
                s:SetBackdropBorderColor(unpack(DROPDOWN_BORDER))
                s.fill:SetVertexColor(unpack(HOVERED_CARD))
                s.label:SetTextColor(unpack(TEXT_PRIMARY))
            end
        end
        local function ApplyHover(s)
            if s._isPrimary then
                s:SetBackdropBorderColor(ACCENT_HOT.r, ACCENT_HOT.g, ACCENT_HOT.b, 0.60)
                s.fill:SetVertexColor(ACCENT_HOT.r, ACCENT_HOT.g, ACCENT_HOT.b, 0.90)
            else
                s:SetBackdropBorderColor(ACCENT.r, ACCENT.g, ACCENT.b, 0.50)
                s.fill:SetVertexColor(0.88, 0.90, 0.92, 0.55)
                s.label:SetTextColor(unpack(TEXT_PRIMARY))
            end
        end

        ApplyIdle(btn)
        btn:SetScript("OnEnter", ApplyHover)
        btn:SetScript("OnLeave", ApplyIdle)
        return btn
    end

    local btnBack = MakeNavBtn(L("Back"), 110, 34, false)
    btnBack:SetPoint("LEFT", bottomBar, "LEFT", 22, 0)
    local btnNext = MakeNavBtn(L("Next"), 140, 34, true)
    btnNext:SetPoint("RIGHT", bottomBar, "RIGHT", -22, 0)
    wiz.btnBack = btnBack
    wiz.btnNext = btnNext

    -- ── State ─────────────────────────────────────────────────
    wiz.currentStep = 1

    -- ── Reusable helpers ──────────────────────────────────────
    local function ClearContent()
        for _, child in pairs({wiz.content:GetChildren()}) do child:Hide(); child:SetParent(nil) end
        for _, region in pairs({wiz.content:GetRegions()}) do region:Hide(); region:SetParent(nil) end
        if wiz.contentScroll then wiz.contentScroll:SetVerticalScroll(0) end
    end

    -- section header (clean minimal)
    local function WizSection(yOff, text)
        text = L(text)
        local lbl = wiz.content:CreateFontString(nil, "OVERLAY")
        SF(lbl, FONT, 11, "")
        lbl:SetPoint("TOPLEFT", 0, -yOff - 2)
        lbl:SetTextColor(unpack(TEXT_PRIMARY))
        lbl:SetText(text)

        local line = wiz.content:CreateTexture(nil, "OVERLAY")
        line:SetHeight(1)
        line:SetPoint("LEFT", lbl, "RIGHT", 10, 0)
        line:SetPoint("RIGHT", wiz.content, "RIGHT", 0, 0)
        line:SetTexture("Interface\\Buttons\\WHITE8X8")
        line:SetVertexColor(unpack(DIVIDER_MED))
        return 20
    end

    -- Clean card style when selected/hovered
    -- StyleCard / MakeSelectCard / MarkCardSelected now live at file scope so
    -- the Appearance panel can use the same picker (see above).


    local function WizToggle(yOff, text, desc, getValue, setValue)
        text = L(text)
        if desc then desc = L(desc) end
        local rowH = desc and 38 or 32
        local row = CreateFrame("Frame", nil, wiz.content, "BackdropTemplate")
        row:SetSize(WIZ_W - 64, rowH)
        row:SetPoint("TOPLEFT", 0, -yOff)

        -- Hover bg
        row.hover = row:CreateTexture(nil, "BACKGROUND")
        row.hover:SetAllPoints()
        row.hover:SetTexture("Interface\\Buttons\\WHITE8X8")
        row.hover:SetVertexColor(0, 0, 0, 0)

        -- Divider
        local divider = row:CreateTexture(nil, "OVERLAY")
        divider:SetHeight(1)
        divider:SetPoint("BOTTOMLEFT", 2, 0)
        divider:SetPoint("BOTTOMRIGHT", -2, 0)
        divider:SetColorTexture(unpack(DIVIDER))

        -- Label and description are bounded on the right so they stop before
        -- the toggle instead of sliding underneath it — long descriptions
        -- (and most translations are longer than the English) used to collide
        -- with the switch. The description wraps and the row grows to fit.
        local TEXT_RIGHT_INSET = 64   -- toggle width + its margins

        local lbl = row:CreateFontString(nil, "OVERLAY")
        SF(lbl, FONT, 11, "")
        lbl:SetPoint("LEFT", 10, desc and 5 or 0)
        lbl:SetPoint("RIGHT", -TEXT_RIGHT_INSET, 0)
        lbl:SetJustifyH("LEFT")
        lbl:SetWordWrap(false)
        lbl:SetTextColor(unpack(TEXT_PRIMARY))
        lbl:SetText(text)
        if desc then
            local descLbl = row:CreateFontString(nil, "OVERLAY")
            SF(descLbl, FONT, 9, "")
            descLbl:SetPoint("TOPLEFT", lbl, "BOTTOMLEFT", 0, -2)
            descLbl:SetPoint("RIGHT", row, "RIGHT", -TEXT_RIGHT_INSET, 0)
            descLbl:SetJustifyH("LEFT")
            descLbl:SetWordWrap(true)
            descLbl:SetTextColor(unpack(TEXT_DIM))
            descLbl:SetText(desc)

            -- Grow the row when the description needed a second line, so the
            -- next row doesn't overlap it.
            local descH = descLbl:GetStringHeight() or 0
            if descH > 12 then
                rowH = rowH + math.ceil(descH - 10)
                row:SetHeight(rowH)
            end
        end

        -- iOS green toggle
        local tog = CreateFrame("Button", nil, row, "BackdropTemplate")
        tog:SetSize(44, 22)
        tog:SetPoint("RIGHT", -10, 0)
        tog:SetBackdrop({edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})

        tog.fill = tog:CreateTexture(nil, "BACKGROUND")
        tog.fill:SetPoint("TOPLEFT", 1, -1)
        tog.fill:SetPoint("BOTTOMRIGHT", -1, 1)
        tog.fill:SetTexture("Interface\\Buttons\\WHITE8X8")

        local knob = tog:CreateTexture(nil, "OVERLAY")
        knob:SetSize(16, 16)
        knob:SetTexture("Interface\\Buttons\\WHITE8X8")

        local function UpdateToggle()
            local on = getValue()
            knob:ClearAllPoints()
            if on then
                tog:SetBackdropBorderColor(TOGGLE_ON.r * 0.7, TOGGLE_ON.g * 0.7, TOGGLE_ON.b * 0.7, 0.55)
                tog.fill:SetVertexColor(TOGGLE_ON.r, TOGGLE_ON.g, TOGGLE_ON.b, 1)
                knob:SetPoint("RIGHT", tog, "RIGHT", -3, 0)
                knob:SetVertexColor(1, 1, 1, 1)
            else
                tog:SetBackdropBorderColor(unpack(TOGGLE_OFF_BORDER))
                tog.fill:SetVertexColor(unpack(TOGGLE_OFF_TRACK))
                knob:SetPoint("LEFT", tog, "LEFT", 3, 0)
                knob:SetVertexColor(1, 1, 1, 1)
            end
        end
        tog:SetScript("OnClick", function()
            setValue(not getValue())
            UpdateToggle()
            LivePreview()
        end)

        row:SetScript("OnEnter", function(self)
            self.hover:SetVertexColor(0, 0, 0, 0.04)
        end)
        row:SetScript("OnLeave", function(self)
            self.hover:SetVertexColor(0, 0, 0, 0)
        end)
        UpdateToggle()
        return rowH + 2
    end

    local function WizCardRow(yOff, options, currentKey, onSelect, cardW, cardH)
        cardW = cardW or 170
        cardH = cardH or 30
        local cards = {}
        local spacing = math.floor((WIZ_W - 64 - (#options * cardW)) / math.max(#options - 1, 1))
        if spacing < 4 then spacing = 4 end
        for i, opt in ipairs(options) do
            local isSelected = (opt.key == currentKey)
            local card = MakeSelectCard(wiz.content, cardW, cardH, opt.label, isSelected, function(c)
                MarkCardSelected(c, cards)
                onSelect(opt.key)
                LivePreview()
            end)
            card:SetPoint("TOPLEFT", (i - 1) * (cardW + spacing), -yOff)
            card.label:ClearAllPoints()
            card.label:SetPoint("CENTER")
            card.check:SetPoint("TOPRIGHT", -2, -2)
            cards[#cards + 1] = card
        end
        return cards, cardH + 4
    end

    ---------------------------------------------------------------
    -- STEP 1: Welcome
    ---------------------------------------------------------------
    local function BuildStep1()
        ClearContent()
        wiz.title:SetText(C.Wordmark())
        wiz.subtitle:SetText("")

        -- The emblem: the addon's logo picture (it was three letters in the
        -- old blue, the one place the brand colours had not reached).
        local logo = wiz.content:CreateTexture(nil, "ARTWORK")
        logo:SetSize(64, 64)
        logo:SetPoint("TOP", 0, -2)
        logo:SetTexture("Interface\\AddOns\\EpicDamageMeter\\Textures\\logo_64")

        -- Glow line under logo
        local logoGlow = wiz.content:CreateTexture(nil, "OVERLAY")
        logoGlow:SetSize(120, 2)
        logoGlow:SetPoint("TOP", logo, "BOTTOM", 0, -2)
        logoGlow:SetColorTexture(1, 1, 1, 1)
        if logoGlow.SetGradient then
            EDM_SG(logoGlow, "HORIZONTAL", ACCENT.r, ACCENT.g, ACCENT.b, 0, ACCENT.r, ACCENT.g, ACCENT.b, 0.6)
        end

        -- Personalized greeting
        local charName = UnitName("player") or "Adventurer"
        local _, charClass = UnitClass("player")
        local classColor = charClass and RAID_CLASS_COLORS[charClass]
        local nameStr = charName
        if classColor then
            nameStr = string.format("|cff%02x%02x%02x%s|r", classColor.r * 255, classColor.g * 255, classColor.b * 255, charName)
        end

        local greeting = wiz.content:CreateFontString(nil, "OVERLAY")
        SF(greeting, FONT, 12, "")
        greeting:SetPoint("TOP", logoGlow, "BOTTOM", 0, -14)
        greeting:SetTextColor(unpack(TEXT_PRIMARY))
        greeting:SetText(string.format(L("Welcome, %s!"), nameStr))

        local tagline = wiz.content:CreateFontString(nil, "OVERLAY")
        SF(tagline, FONT, 10, "")
        tagline:SetPoint("TOP", greeting, "BOTTOM", 0, -6)
        tagline:SetTextColor(unpack(TEXT_SECONDARY))
        tagline:SetText(L("Let's set up your damage meter in a few quick steps."))

        -- Feature card container
        local features = {
            {icon = "|TInterface\\GossipFrame\\HealerGossipIcon:14:14|t", title = L("20+ Premium Themes"), desc = L("Modern, Neon, Glass, Ember and more")},
            {icon = "|TInterface\\MINIMAP\\TRACKING\\Class:14:14|t", title = L("Smart Font Filter"), desc = L("Only fonts with Cyrillic + special chars")},
            {icon = "|TInterface\\Buttons\\UI-GuildButton-PublicNote-Up:14:14|t", title = L("Full Customization"), desc = L("Bars, colors, display, layout, behavior")},
            {icon = "|TInterface\\RAIDFRAME\\ReadyCheck-Ready:14:14|t", title = L("Live Preview"), desc = L("See every change applied instantly")},
        }
        local cardContainer = CreateFrame("Frame", nil, wiz.content)
        cardContainer:SetSize(WIZ_W - 80, #features * 36 + 8)
        cardContainer:SetPoint("TOP", tagline, "BOTTOM", 0, -18)
        for i, feat in ipairs(features) do
            local row = CreateFrame("Frame", nil, cardContainer, "BackdropTemplate")
            row:SetSize(WIZ_W - 100, 32)
            row:SetPoint("TOP", 0, -((i - 1) * 36))
            row:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8"})
            row:SetBackdropColor(BG_CARD[1], BG_CARD[2], BG_CARD[3], 0.55)
            -- Left accent
            local la = row:CreateTexture(nil, "OVERLAY")
            la:SetSize(2, 32)
            la:SetPoint("LEFT", 0, 0)
            la:SetColorTexture(ACCENT.r, ACCENT.g, ACCENT.b, 0.3)
            -- Icon
            local ic = row:CreateFontString(nil, "OVERLAY")
            SF(ic, FONT, 14, "")
            ic:SetPoint("LEFT", 10, 0)
            ic:SetText(feat.icon)
            -- Title
            local ti = row:CreateFontString(nil, "OVERLAY")
            SF(ti, FONT, 10, "")
            ti:SetPoint("LEFT", ic, "RIGHT", 8, 4)
            ti:SetTextColor(unpack(TEXT_PRIMARY))
            ti:SetText(feat.title)
            -- Desc
            local de = row:CreateFontString(nil, "OVERLAY")
            SF(de, FONT, 8, "")
            de:SetPoint("TOPLEFT", ti, "BOTTOMLEFT", 0, -1)
            de:SetTextColor(unpack(TEXT_SECONDARY))
            de:SetText(feat.desc)
        end

        local hint = wiz.content:CreateFontString(nil, "OVERLAY")
        SF(hint, FONT, 8, "")
        hint:SetPoint("BOTTOM", 0, 4)
        hint:SetTextColor(unpack(TEXT_DIM))
        hint:SetText(L("WIZ_HINT_RERUN"))
    end

    ---------------------------------------------------------------
    -- STEP 2: Theme / Skin
    ---------------------------------------------------------------
    local function BuildStep2()
        ClearContent()
        wiz.title:SetText(L("Theme"))
        wiz.subtitle:SetText(L("Step 1/7 — Pick a visual style"))

        -- Description
        local desc = wiz.content:CreateFontString(nil, "OVERLAY")
        SF(desc, FONT, 9, "")
        desc:SetPoint("TOPLEFT", 0, 0)
        desc:SetTextColor(unpack(TEXT_SECONDARY))
        desc:SetText(L("Click a theme to apply it live. Each theme changes bars, colors, title bar and borders."))

        -- Get sorted skin names
        local skinNames = {}
        if Skins and Skins.list then
            for name in pairs(Skins.list) do skinNames[#skinNames + 1] = name end
        end
        table.sort(skinNames, Skins and Skins.NameOrder)

        local scrollFrame = CreateFrame("ScrollFrame", nil, wiz.content, "UIPanelScrollFrameTemplate")
        scrollFrame:SetPoint("TOPLEFT", 0, -18)
        scrollFrame:SetPoint("BOTTOMRIGHT", -22, 0)

        local scrollChild = CreateFrame("Frame", nil, scrollFrame)
        scrollChild:SetWidth(WIZ_W - 80)
        scrollFrame:SetScrollChild(scrollChild)

        local CARD_W, CARD_H = 116, 76
        local COLS = 5
        local SPACING = 7
        local cards = {}
        local currentSkin = p.skin or "Epic"

        for i, name in ipairs(skinNames) do
            local skin = Skins.list[name]
            local row = math.floor((i - 1) / COLS)
            local col = (i - 1) % COLS
            local x = col * (CARD_W + SPACING)
            local y = -(row * (CARD_H + SPACING))

            local isSelected = (name == currentSkin)
            local card = MakeSelectCard(scrollChild, CARD_W, CARD_H, name, isSelected, function(c)
                MarkCardSelected(c, cards)
                p.skin = name
                if Skins.Set then pcall(Skins.Set, Skins, name) end
                LivePreviewFull()
            end)
            card:SetPoint("TOPLEFT", x, y)
            PaintSkinPreview(card, skin, CARD_W)
            cards[#cards + 1] = card
        end

        local totalRows = math.ceil(#skinNames / COLS)
        scrollChild:SetHeight(totalRows * (CARD_H + SPACING) + 10)
    end

    ---------------------------------------------------------------
    -- STEP 3: Font
    ---------------------------------------------------------------
    local function BuildStep3()
        ClearContent()
        wiz.title:SetText(L("Font"))
        wiz.subtitle:SetText(L("Step 2/7 — Cyrillic + special characters verified"))

        local desc = wiz.content:CreateFontString(nil, "OVERLAY")
        SF(desc, FONT, 9, "")
        desc:SetPoint("TOPLEFT", 0, 0)
        desc:SetTextColor(unpack(TEXT_SECONDARY))
        desc:SetText(L("Only fonts that render äöüéèñß and Cyrillic (Ж, ф) correctly are shown."))

        _validatedFonts = nil
        local fontOptions = GetFontOptions()
        local fontNames = {}
        for name in pairs(fontOptions) do fontNames[#fontNames + 1] = name end
        table.sort(fontNames)

        local currentFont = p.bars and p.bars.font or C.DEFAULT_FONT_NAME

        local scrollFrame = CreateFrame("ScrollFrame", nil, wiz.content, "UIPanelScrollFrameTemplate")
        scrollFrame:SetPoint("TOPLEFT", 0, -18)
        scrollFrame:SetPoint("BOTTOMRIGHT", -22, 0)

        local scrollChild = CreateFrame("Frame", nil, scrollFrame)
        scrollChild:SetWidth(WIZ_W - 80)
        scrollFrame:SetScrollChild(scrollChild)

        local ROW_H = 34
        local cards = {}

        for i, name in ipairs(fontNames) do
            local y = -((i - 1) * (ROW_H + 3))
            local isSelected = (name == currentFont)
            local card = MakeSelectCard(scrollChild, WIZ_W - 80, ROW_H, "", isSelected, function(c)
                MarkCardSelected(c, cards)
                if p.bars then p.bars.font = name end
                if p.titleBar then p.titleBar.font = name end
                if p.statusBar then p.statusBar.font = name end
                if p.tooltip then p.tooltip.font = name end
                LivePreview()
            end)
            card:SetPoint("TOPLEFT", 0, y)
            card.label:ClearAllPoints()
            card.label:SetPoint("LEFT", 12, 0)
            card.label:SetJustifyH("LEFT")
            card.check:SetPoint("TOPRIGHT", -6, -4)

            local fontPath = LSM:Fetch("font", name)
            if fontPath then
                pcall(card.label.SetFont, card.label, fontPath, 11, "OUTLINE")
            end
            card.label:SetText(name)

            local preview = card:CreateFontString(nil, "OVERLAY")
            preview:SetPoint("RIGHT", -30, 0)
            if fontPath then
                pcall(preview.SetFont, preview, fontPath, 10, "")
            else
                SF(preview, FONT, 10, "")
            end
            preview:SetTextColor(unpack(TEXT_SECONDARY))
            preview:SetText("AaBb 123 äöüé Жф")

            cards[#cards + 1] = card
        end

        scrollChild:SetHeight(#fontNames * (ROW_H + 3) + 10)
    end

    ---------------------------------------------------------------
    -- STEP 4: Display Options
    ---------------------------------------------------------------
    local function BuildStep4()
        ClearContent()
        wiz.title:SetText(L("Display"))
        wiz.subtitle:SetText(L("Step 3/7 — What to show on bars"))

        local yOff = 0

        -- Bar Overlay Style
        yOff = yOff + WizSection(yOff, "Bar Overlay Style")
        local overlays = {
            {key = "none",     label = "None"},
            {key = "glossy",   label = "Glossy"},
            {key = "shadow",   label = "Shadow"},
            {key = "gradient", label = "Gradient"},
        }
        local curOverlay = p.bars and p.bars.barOverlay or "glossy"
        local overlayW = math.floor((WIZ_W - 64 - 12) / 4)
        local _, oh = WizCardRow(yOff, overlays, curOverlay, function(key)
            if p.bars then p.bars.barOverlay = key end
        end, overlayW, 28)
        yOff = yOff + oh + 4

        -- Number Format
        yOff = yOff + WizSection(yOff, "Number Format")
        local formats = {
            {key = "SHORT", label = "1.2K / 3.4M"},
            {key = "FULL",  label = "1234567"},
            {key = "COMMA", label = "1,234,567"},
        }
        local curFmt = p.display and p.display.numberFormat or "SHORT"
        local fmtW = math.floor((WIZ_W - 64 - 8) / 3)
        local _, fh = WizCardRow(yOff, formats, curFmt, function(key)
            if p.display then p.display.numberFormat = key end
        end, fmtW, 28)
        yOff = yOff + fh + 4

        -- Bar Direction
        yOff = yOff + WizSection(yOff, "Bar Grow Direction")
        local dirs = {
            {key = "DOWN", label = "Top to Bottom"},
            {key = "UP",   label = "Bottom to Top"},
        }
        local curDir = p.bars and p.bars.growDirection or "DOWN"
        local dirW = math.floor((WIZ_W - 64 - 4) / 2)
        local _, dh = WizCardRow(yOff, dirs, curDir, function(key)
            if p.bars then p.bars.growDirection = key end
        end, dirW, 28)
        yOff = yOff + dh + 4

        -- Toggles
        yOff = yOff + WizSection(yOff, "Bar Information")

        yOff = yOff + WizToggle(yOff, "Show Rank Number", "#1, #2, #3 etc.", function()
            return p.bars and p.bars.showRank
        end, function(v) if p.bars then p.bars.showRank = v end end)

        yOff = yOff + WizToggle(yOff, "Show Percentage", "DPS share as %", function()
            return p.bars and p.bars.showPercent
        end, function(v) if p.bars then p.bars.showPercent = v end end)

        yOff = yOff + WizToggle(yOff, "Show Total", "Cumulative damage or healing", function()
            return p.bars and p.bars.showValue
        end, function(v) if p.bars then p.bars.showValue = v end end)

        yOff = yOff + WizToggle(yOff, "Show DPS", "Per-second rate next to the total", function()
            return p.bars and p.bars.showPerSecond ~= false
        end, function(v) if p.bars then p.bars.showPerSecond = v end end)

        yOff = yOff + WizToggle(yOff, "Show Class Icon", "Class/spec icon on bars", function()
            return p.bars and p.bars.showIcon
        end, function(v) if p.bars then p.bars.showIcon = v end end)

        yOff = yOff + WizToggle(yOff, "Use Class Colors", "Color bars by class", function()
            return p.bars and p.bars.useClassColors
        end, function(v) if p.bars then p.bars.useClassColors = v end end)
    end

    ---------------------------------------------------------------
    -- STEP 5: Layout (Size + Scale + Opacity)
    ---------------------------------------------------------------
    local function BuildStep5()
        ClearContent()
        wiz.title:SetText(L("Layout"))
        wiz.subtitle:SetText(L("Step 4/7 — Size, scale and opacity"))

        local yOff = 0

        -- Bar Height
        yOff = yOff + WizSection(yOff, "Bar Height")
        local barSlider = CreateFrame("Slider", nil, wiz.content, "OptionsSliderTemplate")
        barSlider:SetWidth(WIZ_W - 64)
        barSlider:SetHeight(16)
        barSlider:SetPoint("TOPLEFT", 0, -yOff)
        barSlider:SetMinMaxValues(12, 32)
        barSlider:SetValueStep(1)
        barSlider:SetObeyStepOnDrag(true)
        barSlider:SetValue(p.bars and p.bars.height or 18)
        barSlider.Low:SetText("12")
        barSlider.High:SetText("32")
        barSlider.Text:SetText((p.bars and p.bars.height or 18) .. " px")
        barSlider:SetScript("OnValueChanged", function(self, val)
            val = math.floor(val + 0.5)
            self.Text:SetText(val .. " px")
            if p.bars then p.bars.height = val end
            LivePreview()
        end)
        yOff = yOff + 36

        -- Window Size Presets
        yOff = yOff + WizSection(yOff, "Window Size")
        local sizes = {
            {key = "small",  label = "Small (250x150)",  w = 250, h = 150},
            {key = "medium", label = "Medium (300x200)", w = 300, h = 200},
            {key = "large",  label = "Large (400x280)",  w = 400, h = 280},
            {key = "wide",   label = "Wide (450x200)",   w = 450, h = 200},
        }
        local curW = p.window and p.window.width or 300
        local curH = p.window and p.window.height or 200
        local curKey = "medium"
        if curW <= 260 then curKey = "small" elseif curW >= 430 then curKey = "wide" elseif curW >= 350 then curKey = "large" end
        local sizeW = math.floor((WIZ_W - 64 - 12) / 4)
        WizCardRow(yOff, sizes, curKey, function(key)
            for _, sz in ipairs(sizes) do
                if sz.key == key then
                    -- Same reason as the size sliders: the new size has to be
                    -- written into each window's saved geometry, or the next
                    -- ApplySettings restores whatever size it had been dragged
                    -- to and the preset appears to do nothing.
                    if EDM.UI and EDM.UI.SetAllWindowSize then
                        EDM.UI:SetAllWindowSize(sz.w, sz.h)
                    elseif p.window then
                        p.window.width = sz.w; p.window.height = sz.h
                    end
                end
            end
        end, sizeW, 28)
        yOff = yOff + 34

        -- Window Scale
        yOff = yOff + WizSection(yOff, "Window Scale")
        local scaleSlider = CreateFrame("Slider", nil, wiz.content, "OptionsSliderTemplate")
        scaleSlider:SetWidth(WIZ_W - 64)
        scaleSlider:SetHeight(16)
        scaleSlider:SetPoint("TOPLEFT", 0, -yOff)
        scaleSlider:SetMinMaxValues(0.5, 2.0)
        scaleSlider:SetValueStep(0.05)
        scaleSlider:SetObeyStepOnDrag(true)
        scaleSlider:SetValue(p.window and p.window.scale or 1.0)
        scaleSlider.Low:SetText("50%")
        scaleSlider.High:SetText("200%")
        scaleSlider.Text:SetText(math.floor((p.window and p.window.scale or 1.0) * 100 + 0.5) .. "%")
        scaleSlider:SetScript("OnValueChanged", function(self, val)
            val = math.floor(val * 20 + 0.5) / 20
            self.Text:SetText(math.floor(val * 100 + 0.5) .. "%")
            if p.window then p.window.scale = val end
            if EDM.UI and EDM.UI.instances then
                for _, inst in pairs(EDM.UI.instances) do
                    if inst.frame then inst.frame:SetScale(val) end
                end
            end
        end)
        yOff = yOff + 36

        -- Window Opacity
        yOff = yOff + WizSection(yOff, "Window Opacity")
        local opacitySlider = CreateFrame("Slider", nil, wiz.content, "OptionsSliderTemplate")
        opacitySlider:SetWidth(WIZ_W - 64)
        opacitySlider:SetHeight(16)
        opacitySlider:SetPoint("TOPLEFT", 0, -yOff)
        opacitySlider:SetMinMaxValues(0.2, 1.0)
        opacitySlider:SetValueStep(0.05)
        opacitySlider:SetObeyStepOnDrag(true)
        opacitySlider:SetValue(p.window and p.window.opacity or 0.9)
        opacitySlider.Low:SetText("20%")
        opacitySlider.High:SetText("100%")
        opacitySlider.Text:SetText(math.floor((p.window and p.window.opacity or 0.9) * 100 + 0.5) .. "%")
        opacitySlider:SetScript("OnValueChanged", function(self, val)
            val = math.floor(val * 20 + 0.5) / 20
            self.Text:SetText(math.floor(val * 100 + 0.5) .. "%")
            if p.window then p.window.opacity = val end
            if EDM.UI and EDM.UI.instances then
                for _, inst in pairs(EDM.UI.instances) do
                    if inst.frame then inst.frame:SetAlpha(val) end
                end
            end
        end)
        yOff = yOff + 36

        -- Font Size
        yOff = yOff + WizSection(yOff, "Font Size")
        local fontSlider = CreateFrame("Slider", nil, wiz.content, "OptionsSliderTemplate")
        fontSlider:SetWidth(WIZ_W - 64)
        fontSlider:SetHeight(16)
        fontSlider:SetPoint("TOPLEFT", 0, -yOff)
        fontSlider:SetMinMaxValues(8, 16)
        fontSlider:SetValueStep(1)
        fontSlider:SetObeyStepOnDrag(true)
        fontSlider:SetValue(p.bars and p.bars.fontSize or 11)
        fontSlider.Low:SetText("8")
        fontSlider.High:SetText("16")
        fontSlider.Text:SetText((p.bars and p.bars.fontSize or 11) .. " pt")
        fontSlider:SetScript("OnValueChanged", function(self, val)
            val = math.floor(val + 0.5)
            self.Text:SetText(val .. " pt")
            if p.bars then p.bars.fontSize = val end
            LivePreview()
        end)
    end

    ---------------------------------------------------------------
    -- STEP 6: Colors (NEW)
    ---------------------------------------------------------------
    local function BuildStep6()
        ClearContent()
        wiz.title:SetText(L("Colors"))
        wiz.subtitle:SetText(L("Step 5/7 — Rank colors and highlights"))

        local yOff = 0

        yOff = yOff + WizSection(yOff, "Rank Colors (Top 3)")

        yOff = yOff + WizToggle(yOff, "Use Rank Colors", "Gold / Silver / Bronze for top 3 players", function()
            return p.colors and p.colors.useRankColors
        end, function(v) if p.colors then p.colors.useRankColors = v end end)

        -- Rank color preview row
        local previewRow = CreateFrame("Frame", nil, wiz.content, "BackdropTemplate")
        previewRow:SetSize(WIZ_W - 64, 40)
        previewRow:SetPoint("TOPLEFT", 0, -yOff)
        previewRow:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8"})
        previewRow:SetBackdropColor(BG_CARD[1], BG_CARD[2], BG_CARD[3], 0.55)

        local rankNames = {"#1 Gold", "#2 Silver", "#3 Bronze"}
        local rankDefaults = {
            {r = 1.0, g = 0.84, b = 0.0},
            {r = 0.75, g = 0.75, b = 0.75},
            {r = 0.80, g = 0.50, b = 0.20},
        }
        for i = 1, 3 do
            local rc = p.colors and p.colors.rankColors and p.colors.rankColors[i] or rankDefaults[i]
            local barW = math.floor((WIZ_W - 90) / 3)
            local xOff = (i - 1) * (barW + 6) + 8

            local bar = previewRow:CreateTexture(nil, "OVERLAY")
            bar:SetSize(barW, 14)
            bar:SetPoint("LEFT", xOff, 4)
            bar:SetColorTexture(rc.r, rc.g, rc.b, 0.85)

            local lbl = previewRow:CreateFontString(nil, "OVERLAY")
            SF(lbl, FONT, 8, "")
            lbl:SetPoint("TOP", bar, "BOTTOM", 0, -2)
            lbl:SetTextColor(rc.r, rc.g, rc.b)
            lbl:SetText(L(rankNames[i]))
        end
        yOff = yOff + 46

        yOff = yOff + WizSection(yOff, "Player Highlight")

        yOff = yOff + WizToggle(yOff, "Highlight My Bar", "Subtle glow on your own bar", function()
            return p.display and p.display.highlightSelf
        end, function(v) if p.display then p.display.highlightSelf = v end end)

        yOff = yOff + WizToggle(yOff, "My Bar First", "Always show your bar at the top", function()
            return p.bars and p.bars.myBarFirst
        end, function(v) if p.bars then p.bars.myBarFirst = v end end)

        yOff = yOff + 6
        yOff = yOff + WizSection(yOff, "Bar Effects")

        yOff = yOff + WizToggle(yOff, "Bar Animation", "Smooth bar width transitions", function()
            return p.bars and p.bars.animation
        end, function(v) if p.bars then p.bars.animation = v end end)

        yOff = yOff + WizToggle(yOff, "Glow on Hover", "Highlight bar when mouse over", function()
            return p.bars and p.bars.glowOnHover
        end, function(v) if p.bars then p.bars.glowOnHover = v end end)

        yOff = yOff + WizToggle(yOff, "Text Shadow", "Drop shadow on bar text", function()
            return p.bars and p.bars.textShadow
        end, function(v) if p.bars then p.bars.textShadow = v end end)

        yOff = yOff + WizToggle(yOff, "Show Spark", "Bright edge on bar fill", function()
            return p.bars and p.bars.showSpark
        end, function(v) if p.bars then p.bars.showSpark = v end end)
    end

    ---------------------------------------------------------------
    -- STEP 7: Behavior
    ---------------------------------------------------------------
    local function BuildStep7()
        ClearContent()
        wiz.title:SetText(L("Behavior"))
        wiz.subtitle:SetText(L("Step 6/7 — Visibility and automation"))

        local yOff = 0

        yOff = yOff + WizSection(yOff, "Combat Visibility")

        yOff = yOff + WizToggle(yOff, "Show only in combat", "Meter appears in combat, hides after", function()
            return p.visibility and p.visibility.autoShow and p.visibility.autoHide
        end, function(v)
            if p.visibility then
                p.visibility.autoShow = v; p.visibility.autoHide = v
                if v then p.visibility.hideInCombat = false end
            end
        end)

        yOff = yOff + WizToggle(yOff, "Hide in combat", "Meter hides in combat, shows after (for threatmeter overlay)", function()
            return p.visibility and p.visibility.hideInCombat
        end, function(v)
            if p.visibility then
                p.visibility.hideInCombat = v
                if v then p.visibility.autoShow = false; p.visibility.autoHide = false end
            end
        end)

        yOff = yOff + WizToggle(yOff, "Only show in group", "Hide when solo", function()
            return p.visibility and p.visibility.showOnlyInGroup
        end, function(v) if p.visibility then p.visibility.showOnlyInGroup = v end end)

        yOff = yOff + WizToggle(yOff, "Hide in PvP", "Hide in battlegrounds and arenas", function()
            return p.visibility and p.visibility.hideInPvP
        end, function(v) if p.visibility then p.visibility.hideInPvP = v end end)

        yOff = yOff + 6
        yOff = yOff + WizSection(yOff, "Interface")

        yOff = yOff + WizToggle(yOff, "Minimap icon", "Show EDM button on minimap", function()
            return p.minimap and not p.minimap.hide
        end, function(v)
            if p.minimap then p.minimap.hide = not v end
            local LDBIcon = LibStub("LibDBIcon-1.0", true)
            if LDBIcon then
                if v then LDBIcon:Show("EpicDamageMeter") else LDBIcon:Hide("EpicDamageMeter") end
            end
        end)

        yOff = yOff + WizToggle(yOff, "Lock window position", "Prevent accidental dragging", function()
            return p.locked
        end, function(v) p.locked = v end)

        yOff = yOff + WizToggle(yOff, "Auto-switch by role", "Tank = Damage Taken, Healer = Healing", function()
            return p.display and p.display.autoSwitchRole
        end, function(v) if p.display then p.display.autoSwitchRole = v end end)

        yOff = yOff + 6
        yOff = yOff + WizSection(yOff, "Combat")

        yOff = yOff + WizToggle(yOff, "New segment per combat", "Auto-reset data each fight", function()
            return p.combat and p.combat.resetOnCombat
        end, function(v) if p.combat then p.combat.resetOnCombat = v end end)

        yOff = yOff + WizToggle(yOff, "I am a tank", "Track avoidance for yourself (needed where roles aren't assigned)", function()
            return p.combat and p.combat.iamATank
        end, function(v)
            if p.combat then p.combat.iamATank = v end
            -- Re-evaluate the tank cache right away instead of waiting for
            -- the next roster event.
            if EDM.Parser and EDM.Parser.RefreshGroup then EDM.Parser:RefreshGroup() end
        end)

        yOff = yOff + WizToggle(yOff, "Show fight duration", "Display time in status bar", function()
            return p.display and p.display.showDuration
        end, function(v) if p.display then p.display.showDuration = v end end)

        yOff = yOff + WizToggle(yOff, "Show current DPS", "Live DPS in status bar", function()
            return p.display and p.display.showCurrentDPS
        end, function(v) if p.display then p.display.showCurrentDPS = v end end)
    end

    ---------------------------------------------------------------
    -- STEP 8: Done
    ---------------------------------------------------------------
    local function BuildStep8()
        ClearContent()
        wiz.title:SetText(L("All Done!"))
        wiz.subtitle:SetText("")

        local check = wiz.content:CreateTexture(nil, "ARTWORK")
        check:SetSize(64, 64)
        check:SetPoint("TOP", 0, -4)
        check:SetTexture("Interface\\AddOns\\EpicDamageMeter\\Textures\\wizard_ready")

        -- Personalized message
        local charName = UnitName("player") or L("Adventurer")
        local msg = wiz.content:CreateFontString(nil, "OVERLAY")
        SF(msg, FONT, 13, "")
        msg:SetPoint("TOP", check, "BOTTOM", 0, -8)
        msg:SetTextColor(unpack(TEXT_PRIMARY))
        msg:SetText(string.format(L("%s's meter is ready!"), charName))

        -- Summary card
        local summaryCard = CreateFrame("Frame", nil, wiz.content, "BackdropTemplate")
        summaryCard:SetSize(WIZ_W - 100, 120)
        summaryCard:SetPoint("TOP", msg, "BOTTOM", 0, -14)
        summaryCard:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
        summaryCard:SetBackdropColor(BG_CARD[1], BG_CARD[2], BG_CARD[3], 0.65)
        summaryCard:SetBackdropBorderColor(ACCENT.r * 0.6, ACCENT.g * 0.6, ACCENT.b * 0.6, 0.40)
        -- Left accent
        local sAcc = summaryCard:CreateTexture(nil, "OVERLAY")
        sAcc:SetSize(3, 120)
        sAcc:SetPoint("LEFT", 0, 0)
        sAcc:SetColorTexture(ACCENT.r, ACCENT.g, ACCENT.b, 0.4)

        local summaryTitle = summaryCard:CreateFontString(nil, "OVERLAY")
        SF(summaryTitle, FONT, 9, "")
        summaryTitle:SetPoint("TOP", 0, -8)
        summaryTitle:SetTextColor(ACCENT.r, ACCENT.g, ACCENT.b)
        summaryTitle:SetText(L("YOUR CONFIGURATION"))

        local skinName = p.skin or "Epic"
        local fontName = p.bars and p.bars.font or C.DEFAULT_FONT_NAME
        local barH = p.bars and p.bars.height or 18
        local barFontSz = p.bars and p.bars.fontSize or 11
        local winW = p.window and p.window.width or 300
        local winH = p.window and p.window.height or 200
        local winScale = p.window and p.window.scale or 1.0
        local numFmt = p.display and p.display.numberFormat or "SHORT"
        local overlay = p.bars and p.bars.barOverlay or "glossy"

        local summaryText = summaryCard:CreateFontString(nil, "OVERLAY")
        SF(summaryText, FONT, 9, "")
        summaryText:SetPoint("TOPLEFT", 14, -24)
        summaryText:SetPoint("RIGHT", summaryCard, "RIGHT", -14, 0)
        summaryText:SetJustifyH("LEFT")
        summaryText:SetSpacing(2)
        summaryText:SetTextColor(unpack(TEXT_SECONDARY))
        summaryText:SetText(
            "|cffaaaabb" .. L("Theme:") .. "|r " .. skinName ..
            "    |cffaaaabb" .. L("Font:") .. "|r " .. fontName .. "\n" ..
            "|cffaaaabb" .. L("Bars:") .. "|r " .. barH .. "px, " .. barFontSz .. "pt, " .. overlay ..
            "    |cffaaaabb" .. L("Format:") .. "|r " .. numFmt .. "\n" ..
            "|cffaaaabb" .. L("Window:") .. "|r " .. winW .. "x" .. winH .. " @ " .. math.floor(winScale * 100 + 0.5) .. "%"
        )

        -- Tips card
        local tipsCard = CreateFrame("Frame", nil, wiz.content, "BackdropTemplate")
        tipsCard:SetSize(WIZ_W - 100, 70)
        tipsCard:SetPoint("TOP", summaryCard, "BOTTOM", 0, -10)
        tipsCard:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8"})
        tipsCard:SetBackdropColor(BG_CARD[1], BG_CARD[2], BG_CARD[3], 0.55)

        local tipsTitle = tipsCard:CreateFontString(nil, "OVERLAY")
        SF(tipsTitle, FONT, 8, "")
        tipsTitle:SetPoint("TOP", 0, -6)
        tipsTitle:SetTextColor(unpack(TEXT_SECONDARY))
        tipsTitle:SetText(L("QUICK TIPS"))

        local tipsText = tipsCard:CreateFontString(nil, "OVERLAY")
        SF(tipsText, FONT, 8.5, "")
        tipsText:SetPoint("TOPLEFT", 12, -18)
        tipsText:SetPoint("RIGHT", tipsCard, "RIGHT", -12, 0)
        tipsText:SetJustifyH("LEFT")
        tipsText:SetSpacing(2)
        tipsText:SetTextColor(unpack(TEXT_SECONDARY))
        tipsText:SetText(
            "|cff6699bb/edm config|r  " .. L("Open settings") .. "    " ..
            "|cff6699bb/edm reset|r  " .. L("Reset data") .. "    " ..
            "|cff6699bb/edm help|r  " .. L("All commands") .. "\n" ..
            L("Right-click title bar for quick menu") .. "    |cff6699bbShift+click|r " .. L("minimap icon to lock")
        )

        -- Buttons row
        local openBtn = CreateFrame("Button", nil, wiz.content, "BackdropTemplate")
        openBtn:SetSize(180, 30)
        openBtn:SetPoint("BOTTOM", 0, 6)
        openBtn:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
        openBtn:SetBackdropColor(BG_CARD[1], BG_CARD[2], BG_CARD[3], 0.45)
        openBtn:SetBackdropBorderColor(ACCENT.r, ACCENT.g, ACCENT.b, 0.35)
        local openLbl = openBtn:CreateFontString(nil, "OVERLAY")
        SF(openLbl, FONT, 9, "")
        openLbl:SetPoint("CENTER")
        openLbl:SetText(L("Open Full Settings"))
        openLbl:SetTextColor(ACCENT.r, ACCENT.g, ACCENT.b)
        openBtn:SetScript("OnEnter", function(self)
            self:SetBackdropColor(ACCENT.r, ACCENT.g, ACCENT.b, 1)
            self:SetBackdropBorderColor(ACCENT.r, ACCENT.g, ACCENT.b, 0.8)
            openLbl:SetTextColor(1, 1, 1, 1)
        end)
        openBtn:SetScript("OnLeave", function(self)
            self:SetBackdropColor(0.90, 0.93, 0.98, 0.45)
            self:SetBackdropBorderColor(ACCENT.r, ACCENT.g, ACCENT.b, 0.35)
            openLbl:SetTextColor(ACCENT.r, ACCENT.g, ACCENT.b)
        end)
        openBtn:SetScript("OnClick", function()
            Config:CloseSetupWizard()
            C_Timer.After(0.1, function() Config:ShowQuickPanel() end)
        end)
    end

    local stepBuilders = { BuildStep1, BuildStep2, BuildStep3, BuildStep4, BuildStep5, BuildStep6, BuildStep7, BuildStep8 }

    local function UpdateProgress(step)
        for i = 1, WIZ_STEPS do
            local dot = wiz.stepDots[i]
            local lbl = wiz.stepLabels[i]
            if i == step then
                -- Active: accent dot, slightly larger
                dot:SetColorTexture(ACCENT.r, ACCENT.g, ACCENT.b, 1)
                dot:SetSize(10, 10)
                lbl:SetTextColor(unpack(TEXT_PRIMARY))
                SF(lbl, FONT, 8, "")
            elseif i < step then
                -- Completed: accent blue
                dot:SetColorTexture(ACCENT.r, ACCENT.g, ACCENT.b, 1)
                dot:SetSize(8, 8)
                lbl:SetTextColor(ACCENT.r * 0.8, ACCENT.g * 0.8, ACCENT.b * 0.9, 1)
                SF(lbl, FONT, 8, "")
            else
                -- Upcoming: light gray
                dot:SetColorTexture(0.74, 0.75, 0.78, 0.55)
                dot:SetSize(8, 8)
                lbl:SetTextColor(unpack(TEXT_DIM))
                SF(lbl, FONT, 8, "")
            end
        end
        local targetDot = wiz.stepDots[math.min(step, WIZ_STEPS)]
        wiz.progressFill:SetPoint("RIGHT", targetDot, "CENTER", 0, 4)
    end

    local function GoToStep(step)
        wiz.currentStep = step
        stepBuilders[step]()
        UpdateProgress(step)

        btnBack:SetShown(step > 1 and step < WIZ_STEPS)
        if step == WIZ_STEPS then
            btnNext.label:SetText(L("Finish"))
        elseif step == 1 then
            btnNext.label:SetText(L("Get Started"))
        else
            btnNext.label:SetText(L("Next"))
        end
        btnSkip:SetShown(step < WIZ_STEPS)
    end

    btnNext:SetScript("OnClick", function()
        if wiz.currentStep >= WIZ_STEPS then
            Config:CloseSetupWizard()
        else
            GoToStep(wiz.currentStep + 1)
        end
    end)

    btnBack:SetScript("OnClick", function()
        if wiz.currentStep > 1 then
            GoToStep(wiz.currentStep - 1)
        end
    end)

    btnSkip:SetScript("OnClick", function()
        Config:CloseSetupWizard()
    end)

    GoToStep(1)
    wiz:Show()
end

function Config:CloseSetupWizard()
    if EDM.db and EDM.db.char then
        EDM.db.char._setupComplete = true
    end
    if self.wizardFrame then self.wizardFrame:Hide() end
    if self.wizardOverlay then self.wizardOverlay:Hide() end
end

function Config:ShowSetupWizard()
    if not self.wizardFrame then
        self:CreateSetupWizard()
    else
        if self.wizardOverlay then self.wizardOverlay:Show() end
        self.wizardFrame:Show()
    end
end

-- Returns true (show it), false (do not), or nil meaning "cannot tell yet".
--
-- It used to answer true whenever the per-character store was missing, which
-- is the same as answering "no, the user has not done setup" purely because
-- the answer had not loaded yet. That is why the wizard came back after every
-- reload while _setupComplete sat in the saved variables the whole time --
-- this runs one frame after the file loads, well before the database is
-- wired up.
function Config:ShouldShowSetupWizard()
    if not (EDM.db and EDM.db.char) then return nil end
    if EDM.db.char._setupComplete then return false end
    return true
end

C_Timer.After(0, function()
    if EDM.db then
        Config:Register()

        -- Keep asking until there is a real answer. Without this the question
        -- was asked once, a frame after load, and an unloaded database counted
        -- as "never set up".
        local function decideWizard(triesLeft)
            local want = Config:ShouldShowSetupWizard()
            if want == nil then
                if triesLeft > 0 then
                    C_Timer.After(0.5, function() decideWizard(triesLeft - 1) end)
                end
                return
            end
            if want then
                C_Timer.After(1.5, function() Config:ShowSetupWizard() end)
            end
        end
        decideWizard(20)
    end
end)
