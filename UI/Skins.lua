--[[
    EpicDamageMeter - Skins
    Theme definitions, texture registration, per-skin bar/frame styling.
]]

local ADDON_NAME, EDM = ...

EDM.Skins = {}
local Skins = EDM.Skins
local LSM = LibStub("LibSharedMedia-3.0")

Skins.list = {}
Skins.current = "Epic"   -- the default skin (defined in UI/Nova.lua)

local TEXTURE_PATH = "Interface\\AddOns\\EpicDamageMeter\\Textures\\"

-- Register custom textures with LibSharedMedia
-- The default font (Constants C.BRAND_FONT_*), for the clients whose
-- scripts it covers. LSM itself declines it on any other client.
do
    local C = EDM.Constants
    if C and C.BRAND_FONT_PATH and not C.FONT_IS_CJK then
        LSM:Register("font", C.BRAND_FONT_NAME, C.BRAND_FONT_PATH,
            (LSM.LOCALE_BIT_western or 128) + (LSM.LOCALE_BIT_ruRU or 2))
    end
end

LSM:Register("statusbar", "EDM Modern", TEXTURE_PATH .. "statusbar_modern")
LSM:Register("statusbar", "EDM Smooth", TEXTURE_PATH .. "statusbar_smooth")
LSM:Register("statusbar", "EDM Gradient", TEXTURE_PATH .. "statusbar_gradient")
LSM:Register("statusbar", "EDM Glossy", TEXTURE_PATH .. "statusbar_glossy")
LSM:Register("statusbar", "EDM Flat", TEXTURE_PATH .. "statusbar_flat")
LSM:Register("statusbar", "EDM Striped", TEXTURE_PATH .. "statusbar_striped")
LSM:Register("statusbar", "EDM Serenity", TEXTURE_PATH .. "statusbar_serenity")
LSM:Register("statusbar", "EDM Skyline", TEXTURE_PATH .. "statusbar_skyline")
LSM:Register("statusbar", "EDM Neon", TEXTURE_PATH .. "statusbar_neon")
LSM:Register("statusbar", "EDM Carbon", TEXTURE_PATH .. "statusbar_carbon")
LSM:Register("statusbar", "EDM Aurora", TEXTURE_PATH .. "statusbar_aurora")
LSM:Register("statusbar", "EDM Ember", TEXTURE_PATH .. "statusbar_ember")
LSM:Register("statusbar", "EDM Frost", TEXTURE_PATH .. "statusbar_frost")
LSM:Register("statusbar", "EDM Obsidian", TEXTURE_PATH .. "statusbar_obsidian")
LSM:Register("statusbar", "EDM Velvet", TEXTURE_PATH .. "statusbar_velvet")
LSM:Register("statusbar", "EDM Pixel", TEXTURE_PATH .. "statusbar_pixel")
LSM:Register("statusbar", "EDM Metallic", TEXTURE_PATH .. "statusbar_metallic")
LSM:Register("statusbar", "EDM Pulse", TEXTURE_PATH .. "statusbar_pulse")
LSM:Register("statusbar", "EDM Matte", TEXTURE_PATH .. "statusbar_matte")
LSM:Register("statusbar", "EDM Runic", TEXTURE_PATH .. "statusbar_runic")

-- WoW built-in textures
LSM:Register("statusbar", "Blizzard",          "Interface\\TargetingFrame\\UI-StatusBar")
LSM:Register("statusbar", "Blizzard Raid Bar", "Interface\\RaidFrame\\Raid-Bar-Hp-Fill")
LSM:Register("statusbar", "Blizzard Character Skills", "Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar")
LSM:Register("statusbar", "Blizzard Party",    "Interface\\TARGETINGFRAME\\UI-TargetingFrame-BarFill")
LSM:Register("statusbar", "Solid",             "Interface\\Buttons\\WHITE8X8")

-- Overlay textures
Skins.textures = {
    overlayGloss = TEXTURE_PATH .. "overlay_gloss",
    overlayShadow = TEXTURE_PATH .. "overlay_shadow",
    highlightBar = TEXTURE_PATH .. "highlight_bar",
    bgNoise = TEXTURE_PATH .. "bg_noise",
    separator = TEXTURE_PATH .. "separator",
    borderGlow = TEXTURE_PATH .. "border_glow",
    borderAccent = TEXTURE_PATH .. "border_accent",
}

-- Modern: clean flat design, subtle accents
Skins.list["Modern"] = {
    name = "Modern",
    description = "Clean, flat design with subtle accents",

    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.06, g = 0.06, b = 0.09, a = 0.94 },
        border = "Interface\\Buttons\\WHITE8X8",
        borderColor = { r = 0.18, g = 0.20, b = 0.25, a = 1 },
        borderSize = 1,
        borderStyle = "thin",
        inset = 2,
        cornerRadius = 0,
    },

    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.09, g = 0.09, b = 0.13, a = 1 },
        height = 22,
        font = "Fonts\\ARIALN.TTF",
        fontSize = 12,
        fontFlags = "OUTLINE",
        fontColor = { r = 0.85, g = 0.88, b = 0.95, a = 1 },
        style = "accent",
        accentColor = { r = 0.30, g = 0.55, b = 0.90, a = 1 },
        accentHeight = 2,
        gradientStart = { r = 0.09, g = 0.09, b = 0.13, a = 1 },
        gradientEnd = { r = 0.06, g = 0.06, b = 0.09, a = 1 },
    },

    bar = {
        texture = "EDM Modern",
        fallbackTexture = "Interface\\TargetingFrame\\UI-StatusBar",
        height = 16,
        spacing = 1,
        backgroundColor = { r = 0.10, g = 0.10, b = 0.13, a = 0.55 },
        font = "Fonts\\ARIALN.TTF",
        fontSize = 11,
        fontFlags = "OUTLINE",
        fontColor = { r = 0.92, g = 0.92, b = 0.96, a = 1 },
        rankFont = "Fonts\\ARIALN.TTF",
        rankFontSize = 9,
        iconSize = 14,
        padding = 2,
        showShadow = false,
        shadowColor = { r = 0, g = 0, b = 0, a = 0 },
        shadowOffset = 0,
        glowOnHover = true,
        glowColor = { r = 0.30, g = 0.55, b = 0.90, a = 0.15 },
        -- Enhanced skin properties
        barStyle = "flat",
        borderStyle = "thin",
        borderColor = { r = 0.15, g = 0.17, b = 0.22, a = 0.6 },
        iconStyle = "square",
        valuePosition = "right",
        textShadow = true,
        classColorBg = false,
    },

    -- Per-skin visual effects + layout
    effects = {
        overlay = "topShine",
        overlayColor = { r = 1, g = 1, b = 1, a = 0.20 },
        sparkColor = { r = 0.40, g = 0.65, b = 1.0 },
        sparkIntensity = 0.7,
        animSpeed = 0.30,
        animStyle = "smooth",
        accentBottom = { r = 0.30, g = 0.55, b = 0.90, a = 0.5 },
        flashColor = { r = 1, g = 1, b = 1 },
        hoverStyle = "glow",
        -- Layout: clean standard
        iconShape = "square",
        valuePosition = "right",
        rankStyle = "number",
        bgStyle = "gradient",
        bgDirection = "VERTICAL",
    },

    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.06, g = 0.06, b = 0.09, a = 0.96 },
        borderColor = { r = 0.22, g = 0.24, b = 0.30, a = 1 },
        headerFont = "Fonts\\ARIALN.TTF",
        headerFontSize = 13,
        headerFontFlags = "OUTLINE",
        font = "Fonts\\ARIALN.TTF",
        fontSize = 11,
        fontFlags = "",
        padding = 10,
    },

    scrollbar = {
        width = 6,
        backgroundColor = { r = 0.10, g = 0.10, b = 0.14, a = 0.7 },
        thumbColor = { r = 0.30, g = 0.32, b = 0.40, a = 0.85 },
        thumbHoverColor = { r = 0.40, g = 0.55, b = 0.85, a = 1 },
    },

    button = {
        backgroundColor = { r = 0.12, g = 0.12, b = 0.16, a = 1 },
        hoverColor = { r = 0.18, g = 0.22, b = 0.32, a = 1 },
        pressedColor = { r = 0.08, g = 0.08, b = 0.11, a = 1 },
        font = "Fonts\\ARIALN.TTF",
        fontSize = 10,
        fontFlags = "",
    },

    graph = {
        backgroundColor = { r = 0.04, g = 0.04, b = 0.06, a = 0.95 },
        gridColor = { r = 0.14, g = 0.14, b = 0.18, a = 0.4 },
        lineWidth = 2,
        damageColor = { r = 0.85, g = 0.25, b = 0.25, a = 1 },
        healingColor = { r = 0.25, g = 0.85, b = 0.40, a = 1 },
        legendFont = "Fonts\\ARIALN.TTF",
        legendFontSize = 10,
    },
}

-- Neon: cyberpunk style, glowing borders and bright accents
Skins.list["Neon"] = {
    name = "Neon",
    description = "Cyberpunk style with neon glow effects",

    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.02, g = 0.02, b = 0.06, a = 0.92 },
        border = TEXTURE_PATH .. "border_glow",
        borderColor = { r = 0.0, g = 0.70, b = 0.90, a = 0.70 },
        borderSize = 3,
        borderStyle = "glow",
        inset = 3,
        cornerRadius = 0,
    },

    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.03, g = 0.03, b = 0.10, a = 0.98 },
        height = 26,
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 13,
        fontFlags = "OUTLINE",
        fontColor = { r = 0.0, g = 1.0, b = 1.0, a = 1 },
        style = "gradient",
        accentColor = { r = 0.0, g = 0.90, b = 1.0, a = 1 },
        accentHeight = 3,
        gradientStart = { r = 0.0, g = 0.15, b = 0.25, a = 0.5 },
        gradientEnd = { r = 0.02, g = 0.02, b = 0.08, a = 0.2 },
    },

    bar = {
        texture = "EDM Serenity",
        fallbackTexture = "Interface\\TargetingFrame\\UI-StatusBar",
        height = 22,
        spacing = 3,
        backgroundColor = { r = 0.02, g = 0.02, b = 0.06, a = 0.65 },
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 12,
        fontFlags = "OUTLINE",
        fontColor = { r = 1, g = 1, b = 1, a = 1 },
        rankFont = "Fonts\\FRIZQT__.TTF",
        rankFontSize = 10,
        iconSize = 20,
        padding = 4,
        showShadow = true,
        shadowColor = { r = 0, g = 0.4, b = 0.5, a = 0.6 },
        shadowOffset = 2,
        glowOnHover = true,
        glowColor = { r = 0, g = 1, b = 1, a = 0.35 },
        -- Enhanced skin properties
        barStyle = "gradient",
        borderStyle = "accent",
        borderColor = { r = 0.0, g = 0.70, b = 0.90, a = 0.45 },
        iconStyle = "circle",
        valuePosition = "overlay",
        textShadow = true,
        classColorBg = true,
    },

    effects = {
        overlay = "innerGlow",
        overlayColor = { r = 0, g = 0.9, b = 1.0, a = 0.30 },
        sparkColor = { r = 0, g = 1, b = 1 },
        sparkIntensity = 1.0,
        animSpeed = 0.20,
        animStyle = "snappy",
        accentTop = { r = 0, g = 0.8, b = 1.0, a = 0.7 },
        accentBottom = { r = 0, g = 0.8, b = 1.0, a = 0.7 },
        innerGlowTop = { r = 0, g = 0.6, b = 0.8, a = 0.35 },
        innerGlowBottom = { r = 0, g = 0.4, b = 0.6, a = 0.25 },
        flashColor = { r = 0, g = 1, b = 1 },
        hoverStyle = "neonPulse",
        -- Layout: cyberpunk overlay style
        iconShape = "round",
        valuePosition = "overlay",
        rankStyle = "dot",
        bgStyle = "dark",
        bgDirection = "HORIZONTAL",
    },

    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.02, g = 0.02, b = 0.07, a = 0.98 },
        borderColor = { r = 0.0, g = 0.75, b = 1.0, a = 0.8 },
        headerFont = "Fonts\\FRIZQT__.TTF",
        headerFontSize = 14,
        headerFontFlags = "OUTLINE",
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 11,
        fontFlags = "",
        padding = 14,
    },

    scrollbar = {
        width = 10,
        backgroundColor = { r = 0.02, g = 0.02, b = 0.06, a = 0.85 },
        thumbColor = { r = 0.0, g = 0.45, b = 0.55, a = 0.90 },
        thumbHoverColor = { r = 0.0, g = 0.80, b = 1.0, a = 1 },
    },

    button = {
        backgroundColor = { r = 0.0, g = 0.15, b = 0.22, a = 1 },
        hoverColor = { r = 0.0, g = 0.30, b = 0.45, a = 1 },
        pressedColor = { r = 0.0, g = 0.08, b = 0.12, a = 1 },
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 10,
        fontFlags = "OUTLINE",
    },

    graph = {
        backgroundColor = { r = 0.01, g = 0.01, b = 0.04, a = 0.97 },
        gridColor = { r = 0.0, g = 0.25, b = 0.35, a = 0.3 },
        lineWidth = 3,
        damageColor = { r = 1.0, g = 0.10, b = 0.45, a = 1 },
        healingColor = { r = 0.0, g = 1.0, b = 0.50, a = 1 },
        legendFont = "Fonts\\FRIZQT__.TTF",
        legendFontSize = 10,
    },
}

-- Classic WoW: authentic WoW UI, ornate borders and gold accents
Skins.list["Classic WoW"] = {
    name = "Classic WoW",
    description = "Authentic World of Warcraft UI style",

    window = {
        background = "Interface\\DialogFrame\\UI-DialogBox-Background",
        backgroundColor = { r = 0.0, g = 0.0, b = 0.0, a = 0.80 },
        border = "Interface\\DialogFrame\\UI-DialogBox-Border",
        borderColor = { r = 1, g = 1, b = 1, a = 1 },
        borderSize = 16,
        borderStyle = "thick",
        inset = 8,
        cornerRadius = 0,
    },

    titleBar = {
        background = "Interface\\DialogFrame\\UI-DialogBox-Header",
        backgroundColor = { r = 0.0, g = 0.0, b = 0.0, a = 0.0 },
        height = 32,
        font = "Fonts\\MORPHEUS.TTF",
        fontSize = 16,
        fontFlags = "",
        fontColor = { r = 1.0, g = 0.82, b = 0.0, a = 1 },
        style = "flat",
        accentColor = { r = 0.75, g = 0.60, b = 0.15, a = 1 },
        accentHeight = 0,
    },

    bar = {
        texture = "Interface\\TargetingFrame\\UI-StatusBar",
        fallbackTexture = "Interface\\TargetingFrame\\UI-StatusBar",
        height = 18,
        spacing = 1,
        backgroundColor = { r = 0.0, g = 0.0, b = 0.0, a = 0.50 },
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 11,
        fontFlags = "OUTLINE",
        fontColor = { r = 1, g = 1, b = 1, a = 1 },
        rankFont = "Fonts\\FRIZQT__.TTF",
        rankFontSize = 9,
        iconSize = 16,
        padding = 2,
        showShadow = true,
        shadowColor = { r = 0, g = 0, b = 0, a = 0.8 },
        shadowOffset = 1,
        glowOnHover = true,
        glowColor = { r = 1, g = 0.82, b = 0, a = 0.20 },
        -- Enhanced skin properties
        barStyle = "textured",
        borderStyle = "thin",
        borderColor = { r = 0.45, g = 0.35, b = 0.10, a = 0.5 },
        iconStyle = "square",
        valuePosition = "right",
        textShadow = true,
        classColorBg = false,
    },

    tooltip = {
        background = "Interface\\Tooltips\\UI-Tooltip-Background",
        backgroundColor = { r = 0.0, g = 0.0, b = 0.0, a = 1 },
        borderColor = { r = 1, g = 1, b = 1, a = 1 },
        headerFont = "Fonts\\MORPHEUS.TTF",
        headerFontSize = 14,
        headerFontFlags = "",
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 11,
        fontFlags = "",
        padding = 12,
    },

    scrollbar = {
        width = 16,
        backgroundColor = { r = 0.0, g = 0.0, b = 0.0, a = 0.3 },
        thumbColor = { r = 0.55, g = 0.50, b = 0.35, a = 1 },
        thumbHoverColor = { r = 0.75, g = 0.65, b = 0.40, a = 1 },
    },

    button = {
        backgroundColor = { r = 0.25, g = 0.20, b = 0.10, a = 1 },
        hoverColor = { r = 0.40, g = 0.30, b = 0.15, a = 1 },
        pressedColor = { r = 0.15, g = 0.12, b = 0.06, a = 1 },
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 11,
        fontFlags = "",
    },

    graph = {
        backgroundColor = { r = 0.0, g = 0.0, b = 0.0, a = 0.90 },
        gridColor = { r = 0.30, g = 0.25, b = 0.15, a = 0.4 },
        lineWidth = 2,
        damageColor = { r = 1.0, g = 0.20, b = 0.20, a = 1 },
        healingColor = { r = 0.20, g = 1.0, b = 0.20, a = 1 },
        legendFont = "Fonts\\FRIZQT__.TTF",
        legendFontSize = 10,
    },
}

-- ElvUI: pixel-perfect minimalist, ultra-compact
Skins.list["ElvUI"] = {
    name = "ElvUI",
    description = "Pixel-perfect minimalist design",

    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.08, g = 0.08, b = 0.08, a = 0.88 },
        border = "Interface\\Buttons\\WHITE8X8",
        borderColor = { r = 0.0, g = 0.0, b = 0.0, a = 1 },
        borderSize = 1,
        borderStyle = "none",
        inset = 1,
        cornerRadius = 0,
    },

    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.12, g = 0.12, b = 0.12, a = 1 },
        height = 16,
        font = "Fonts\\ARIALN.TTF",
        fontSize = 10,
        fontFlags = "OUTLINE",
        fontColor = { r = 0.85, g = 0.70, b = 0.0, a = 1 },
        style = "flat",
        accentColor = { r = 0, g = 0, b = 0, a = 0 },
        accentHeight = 0,
    },

    bar = {
        texture = "EDM Flat",
        fallbackTexture = "Interface\\TargetingFrame\\UI-StatusBar",
        height = 14,
        spacing = 1,
        backgroundColor = { r = 0.10, g = 0.10, b = 0.10, a = 0.75 },
        font = "Fonts\\ARIALN.TTF",
        fontSize = 10,
        fontFlags = "OUTLINE",
        fontColor = { r = 0.90, g = 0.90, b = 0.90, a = 1 },
        rankFont = "Fonts\\ARIALN.TTF",
        rankFontSize = 8,
        iconSize = 0,
        padding = 1,
        showShadow = false,
        shadowColor = { r = 0, g = 0, b = 0, a = 0 },
        shadowOffset = 0,
        glowOnHover = false,
        glowColor = { r = 1, g = 1, b = 1, a = 0.05 },
        -- Enhanced skin properties
        barStyle = "flat",
        borderStyle = "none",
        borderColor = { r = 0, g = 0, b = 0, a = 0 },
        iconStyle = "none",
        valuePosition = "overlay",
        textShadow = false,
        classColorBg = true,
    },

    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.08, g = 0.08, b = 0.08, a = 0.96 },
        borderColor = { r = 0.0, g = 0.0, b = 0.0, a = 1 },
        headerFont = "Fonts\\ARIALN.TTF",
        headerFontSize = 12,
        headerFontFlags = "OUTLINE",
        font = "Fonts\\ARIALN.TTF",
        fontSize = 10,
        fontFlags = "",
        padding = 6,
    },

    scrollbar = {
        width = 4,
        backgroundColor = { r = 0.10, g = 0.10, b = 0.10, a = 1 },
        thumbColor = { r = 0.28, g = 0.28, b = 0.28, a = 1 },
        thumbHoverColor = { r = 0.45, g = 0.45, b = 0.45, a = 1 },
    },

    button = {
        backgroundColor = { r = 0.12, g = 0.12, b = 0.12, a = 1 },
        hoverColor = { r = 0.18, g = 0.18, b = 0.18, a = 1 },
        pressedColor = { r = 0.06, g = 0.06, b = 0.06, a = 1 },
        font = "Fonts\\ARIALN.TTF",
        fontSize = 10,
        fontFlags = "OUTLINE",
    },

    graph = {
        backgroundColor = { r = 0.06, g = 0.06, b = 0.06, a = 0.95 },
        gridColor = { r = 0.16, g = 0.16, b = 0.16, a = 0.4 },
        lineWidth = 1,
        damageColor = { r = 0.75, g = 0.25, b = 0.25, a = 1 },
        healingColor = { r = 0.25, g = 0.75, b = 0.30, a = 1 },
        legendFont = "Fonts\\ARIALN.TTF",
        legendFontSize = 9,
    },
}

-- Glass: translucent frosted glass, glossy bars
Skins.list["Glass"] = {
    name = "Glass",
    description = "Translucent frosted glass effect",

    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.12, g = 0.14, b = 0.20, a = 0.55 },
        border = TEXTURE_PATH .. "border_glow",
        borderColor = { r = 0.55, g = 0.60, b = 0.75, a = 0.50 },
        borderSize = 3,
        borderStyle = "glow",
        inset = 3,
        cornerRadius = 0,
    },

    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.18, g = 0.20, b = 0.28, a = 0.70 },
        height = 26,
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 13,
        fontFlags = "OUTLINE",
        fontColor = { r = 1.0, g = 1.0, b = 1.0, a = 0.95 },
        style = "gradient",
        accentColor = { r = 0.65, g = 0.75, b = 1.0, a = 0.6 },
        accentHeight = 1,
        gradientStart = { r = 0.30, g = 0.32, b = 0.42, a = 0.45 },
        gradientEnd = { r = 0.12, g = 0.14, b = 0.20, a = 0.30 },
    },

    bar = {
        texture = "EDM Glossy",
        fallbackTexture = "Interface\\TargetingFrame\\UI-StatusBar",
        height = 20,
        spacing = 2,
        backgroundColor = { r = 0.10, g = 0.12, b = 0.16, a = 0.40 },
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 12,
        fontFlags = "OUTLINE",
        fontColor = { r = 1, g = 1, b = 1, a = 1 },
        rankFont = "Fonts\\FRIZQT__.TTF",
        rankFontSize = 10,
        iconSize = 20,
        padding = 4,
        showShadow = true,
        shadowColor = { r = 0, g = 0, b = 0, a = 0.35 },
        shadowOffset = 1,
        glowOnHover = true,
        glowColor = { r = 0.70, g = 0.80, b = 1.0, a = 0.25 },
        -- Enhanced skin properties
        barStyle = "glossy",
        borderStyle = "thin",
        borderColor = { r = 0.50, g = 0.55, b = 0.70, a = 0.35 },
        iconStyle = "rounded",
        valuePosition = "right",
        textShadow = true,
        classColorBg = false,
    },

    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.10, g = 0.12, b = 0.18, a = 0.88 },
        borderColor = { r = 0.50, g = 0.55, b = 0.70, a = 0.65 },
        headerFont = "Fonts\\FRIZQT__.TTF",
        headerFontSize = 14,
        headerFontFlags = "OUTLINE",
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 11,
        fontFlags = "",
        padding = 14,
    },

    scrollbar = {
        width = 8,
        backgroundColor = { r = 0.12, g = 0.14, b = 0.18, a = 0.45 },
        thumbColor = { r = 0.45, g = 0.50, b = 0.65, a = 0.65 },
        thumbHoverColor = { r = 0.60, g = 0.65, b = 0.80, a = 0.85 },
    },

    button = {
        backgroundColor = { r = 0.18, g = 0.20, b = 0.28, a = 0.65 },
        hoverColor = { r = 0.28, g = 0.30, b = 0.40, a = 0.75 },
        pressedColor = { r = 0.12, g = 0.14, b = 0.20, a = 0.55 },
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 10,
        fontFlags = "OUTLINE",
    },

    graph = {
        backgroundColor = { r = 0.06, g = 0.08, b = 0.12, a = 0.60 },
        gridColor = { r = 0.25, g = 0.28, b = 0.35, a = 0.30 },
        lineWidth = 2,
        damageColor = { r = 1.0, g = 0.35, b = 0.35, a = 0.85 },
        healingColor = { r = 0.35, g = 1.0, b = 0.50, a = 0.85 },
        legendFont = "Fonts\\FRIZQT__.TTF",
        legendFontSize = 10,
    },
}

-- Ember: warm fire theme, bold styling
Skins.list["Ember"] = {
    name = "Ember",
    description = "Warm fire theme with bold ember accents",

    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.08, g = 0.04, b = 0.02, a = 0.94 },
        border = TEXTURE_PATH .. "border_accent",
        borderColor = { r = 0.50, g = 0.22, b = 0.08, a = 0.85 },
        borderSize = 2,
        borderStyle = "thick",
        inset = 3,
        cornerRadius = 0,
    },

    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.14, g = 0.06, b = 0.02, a = 1 },
        height = 26,
        font = "Fonts\\SKURRI.TTF",
        fontSize = 14,
        fontFlags = "OUTLINE",
        fontColor = { r = 1.0, g = 0.70, b = 0.30, a = 1 },
        style = "accent",
        accentColor = { r = 0.90, g = 0.40, b = 0.05, a = 1 },
        accentHeight = 3,
        gradientStart = { r = 0.25, g = 0.10, b = 0.04, a = 1 },
        gradientEnd = { r = 0.10, g = 0.04, b = 0.02, a = 1 },
    },

    bar = {
        texture = "EDM Gradient",
        fallbackTexture = "Interface\\TargetingFrame\\UI-StatusBar",
        height = 20,
        spacing = 2,
        backgroundColor = { r = 0.12, g = 0.05, b = 0.02, a = 0.70 },
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 12,
        fontFlags = "OUTLINE",
        fontColor = { r = 1.0, g = 0.95, b = 0.85, a = 1 },
        rankFont = "Fonts\\FRIZQT__.TTF",
        rankFontSize = 10,
        iconSize = 18,
        padding = 3,
        showShadow = true,
        shadowColor = { r = 0.40, g = 0.10, b = 0.0, a = 0.5 },
        shadowOffset = 2,
        glowOnHover = true,
        glowColor = { r = 1.0, g = 0.50, b = 0.10, a = 0.30 },
        -- Enhanced skin properties
        barStyle = "gradient",
        borderStyle = "accent",
        borderColor = { r = 0.60, g = 0.25, b = 0.05, a = 0.50 },
        iconStyle = "square",
        valuePosition = "right",
        textShadow = true,
        classColorBg = false,
    },

    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.10, g = 0.04, b = 0.02, a = 0.98 },
        borderColor = { r = 0.55, g = 0.25, b = 0.10, a = 1 },
        headerFont = "Fonts\\SKURRI.TTF",
        headerFontSize = 14,
        headerFontFlags = "OUTLINE",
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 11,
        fontFlags = "",
        padding = 12,
    },

    scrollbar = {
        width = 8,
        backgroundColor = { r = 0.10, g = 0.05, b = 0.02, a = 0.85 },
        thumbColor = { r = 0.50, g = 0.22, b = 0.08, a = 0.90 },
        thumbHoverColor = { r = 0.70, g = 0.35, b = 0.12, a = 1 },
    },

    button = {
        backgroundColor = { r = 0.20, g = 0.08, b = 0.03, a = 1 },
        hoverColor = { r = 0.35, g = 0.15, b = 0.05, a = 1 },
        pressedColor = { r = 0.12, g = 0.05, b = 0.02, a = 1 },
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 10,
        fontFlags = "OUTLINE",
    },

    graph = {
        backgroundColor = { r = 0.06, g = 0.03, b = 0.01, a = 0.96 },
        gridColor = { r = 0.25, g = 0.10, b = 0.05, a = 0.4 },
        lineWidth = 3,
        damageColor = { r = 1.0, g = 0.40, b = 0.10, a = 1 },
        healingColor = { r = 0.45, g = 1.0, b = 0.55, a = 1 },
        legendFont = "Fonts\\FRIZQT__.TTF",
        legendFontSize = 10,
    },
}

-- Midnight: dark purple, inspired by WoW Midnight expansion
Skins.list["Midnight"] = {
    name = "Midnight",
    description = "Dark purple theme for the Midnight expansion",

    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.06, g = 0.04, b = 0.10, a = 0.94 },
        border = TEXTURE_PATH .. "border_accent",
        borderColor = { r = 0.45, g = 0.25, b = 0.65, a = 0.7 },
        borderSize = 2,
        borderStyle = "accent",
        inset = 2,
        cornerRadius = 0,
    },

    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.10, g = 0.06, b = 0.16, a = 0.98 },
        height = 24,
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 11,
        fontFlags = "OUTLINE",
        fontColor = { r = 0.80, g = 0.70, b = 0.95, a = 1 },
        style = "gradient",
        accentColor = { r = 0.55, g = 0.30, b = 0.85, a = 0.6 },
        accentHeight = 2,
        gradientStart = { r = 0.14, g = 0.08, b = 0.22, a = 0.98 },
        gradientEnd = { r = 0.06, g = 0.04, b = 0.10, a = 0.98 },
    },

    bar = {
        texture = "EDM Gradient",
        fallbackTexture = "Interface\\TargetingFrame\\UI-StatusBar",
        height = 19,
        spacing = 1,
        backgroundColor = { r = 0.04, g = 0.02, b = 0.06, a = 0.85 },
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 11,
        fontFlags = "OUTLINE",
        fontColor = { r = 0.88, g = 0.80, b = 1.0, a = 1 },
        rankFont = "Fonts\\FRIZQT__.TTF",
        rankFontSize = 9,
        iconSize = 18,
        padding = 3,
        showShadow = true,
        shadowColor = { r = 0, g = 0, b = 0, a = 0.5 },
        shadowOffset = 1,
        glowOnHover = true,
        glowColor = { r = 0.60, g = 0.35, b = 0.90, a = 0.20 },
        barStyle = "gradient",
        borderStyle = "accent",
        borderColor = { r = 0.35, g = 0.20, b = 0.50, a = 0.3 },
        iconStyle = "square",
        valuePosition = "right",
        textShadow = true,
        classColorBg = false,
    },

    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.06, g = 0.04, b = 0.10, a = 0.95 },
        borderColor = { r = 0.45, g = 0.25, b = 0.65, a = 0.8 },
        headerFont = "Fonts\\FRIZQT__.TTF",
        headerFontSize = 13,
        headerFontFlags = "OUTLINE",
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 10,
        fontFlags = "",
        padding = 12,
    },

    scrollbar = {
        width = 6,
        backgroundColor = { r = 0.08, g = 0.05, b = 0.12, a = 0.6 },
        thumbColor = { r = 0.45, g = 0.25, b = 0.65, a = 0.7 },
        thumbHoverColor = { r = 0.60, g = 0.35, b = 0.85, a = 0.9 },
    },

    button = {
        backgroundColor = { r = 0.12, g = 0.08, b = 0.18, a = 0.8 },
        hoverColor = { r = 0.20, g = 0.12, b = 0.30, a = 0.9 },
        pressedColor = { r = 0.08, g = 0.04, b = 0.12, a = 0.7 },
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 10,
        fontFlags = "OUTLINE",
    },

    graph = {
        backgroundColor = { r = 0.04, g = 0.02, b = 0.06, a = 0.85 },
        gridColor = { r = 0.20, g = 0.12, b = 0.30, a = 0.4 },
        lineWidth = 2.5,
        damageColor = { r = 0.85, g = 0.30, b = 0.30, a = 1 },
        healingColor = { r = 0.40, g = 0.90, b = 0.55, a = 1 },
        legendFont = "Fonts\\FRIZQT__.TTF",
        legendFontSize = 10,
    },
}

-- Frost: icy blue and white
Skins.list["Frost"] = {
    name = "Frost",
    description = "Icy blue and white frost theme",

    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.08, g = 0.12, b = 0.18, a = 0.92 },
        border = TEXTURE_PATH .. "border_glow",
        borderColor = { r = 0.40, g = 0.65, b = 0.90, a = 0.5 },
        borderSize = 2,
        borderStyle = "glow",
        inset = 2,
        cornerRadius = 0,
    },

    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.10, g = 0.16, b = 0.24, a = 0.98 },
        height = 22,
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 10,
        fontFlags = "OUTLINE",
        fontColor = { r = 0.85, g = 0.92, b = 1.0, a = 1 },
        style = "gradient",
        accentColor = { r = 0.45, g = 0.75, b = 1.0, a = 0.5 },
        accentHeight = 1,
        gradientStart = { r = 0.14, g = 0.22, b = 0.32, a = 0.98 },
        gradientEnd = { r = 0.08, g = 0.12, b = 0.18, a = 0.98 },
    },

    bar = {
        texture = "EDM Serenity",
        fallbackTexture = "Interface\\TargetingFrame\\UI-StatusBar",
        height = 18,
        spacing = 1,
        backgroundColor = { r = 0.05, g = 0.08, b = 0.12, a = 0.85 },
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 11,
        fontFlags = "OUTLINE",
        fontColor = { r = 0.90, g = 0.95, b = 1.0, a = 1 },
        rankFont = "Fonts\\FRIZQT__.TTF",
        rankFontSize = 9,
        iconSize = 16,
        padding = 3,
        showShadow = false,
        shadowColor = { r = 0, g = 0, b = 0, a = 0.3 },
        shadowOffset = 1,
        glowOnHover = true,
        glowColor = { r = 0.50, g = 0.75, b = 1.0, a = 0.20 },
        barStyle = "flat",
        borderStyle = "thin",
        borderColor = { r = 0.30, g = 0.50, b = 0.70, a = 0.25 },
        iconStyle = "square",
        valuePosition = "right",
        textShadow = true,
        classColorBg = false,
    },

    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.06, g = 0.10, b = 0.16, a = 0.95 },
        borderColor = { r = 0.35, g = 0.55, b = 0.80, a = 0.8 },
        headerFont = "Fonts\\FRIZQT__.TTF",
        headerFontSize = 13,
        headerFontFlags = "OUTLINE",
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 10,
        fontFlags = "",
        padding = 12,
    },

    scrollbar = {
        width = 5,
        backgroundColor = { r = 0.06, g = 0.10, b = 0.15, a = 0.5 },
        thumbColor = { r = 0.35, g = 0.55, b = 0.80, a = 0.6 },
        thumbHoverColor = { r = 0.50, g = 0.70, b = 0.95, a = 0.8 },
    },

    button = {
        backgroundColor = { r = 0.10, g = 0.16, b = 0.24, a = 0.7 },
        hoverColor = { r = 0.15, g = 0.24, b = 0.36, a = 0.85 },
        pressedColor = { r = 0.06, g = 0.10, b = 0.16, a = 0.6 },
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 10,
        fontFlags = "OUTLINE",
    },

    graph = {
        backgroundColor = { r = 0.05, g = 0.08, b = 0.12, a = 0.85 },
        gridColor = { r = 0.20, g = 0.30, b = 0.45, a = 0.35 },
        lineWidth = 2,
        damageColor = { r = 0.90, g = 0.35, b = 0.35, a = 1 },
        healingColor = { r = 0.35, g = 0.85, b = 0.55, a = 1 },
        legendFont = "Fonts\\FRIZQT__.TTF",
        legendFontSize = 10,
    },
}

-- Toxic: green and black hacker theme
Skins.list["Toxic"] = {
    name = "Toxic",
    description = "Green and black hacker style theme",

    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.02, g = 0.06, b = 0.02, a = 0.95 },
        border = TEXTURE_PATH .. "border_glow",
        borderColor = { r = 0.15, g = 0.60, b = 0.15, a = 0.6 },
        borderSize = 2,
        borderStyle = "glow",
        inset = 2,
        cornerRadius = 0,
    },

    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.04, g = 0.10, b = 0.04, a = 0.98 },
        height = 22,
        font = "Fonts\\FRIZQT__.TTF",
        fontSize = 10,
        fontFlags = "OUTLINE",
        fontColor = { r = 0.30, g = 0.95, b = 0.30, a = 1 },
        style = "flat",
        accentColor = { r = 0.20, g = 0.80, b = 0.20, a = 0.7 },
        accentHeight = 1,
    },

    bar = {
        texture = "EDM Striped",
        fallbackTexture = "Interface\\TargetingFrame\\UI-StatusBar",
        height = 17,
        spacing = 1,
        backgroundColor = { r = 0.01, g = 0.03, b = 0.01, a = 0.90 },
        font = "Fonts\\ARIALN.TTF",
        fontSize = 10,
        fontFlags = "OUTLINE",
        fontColor = { r = 0.40, g = 1.0, b = 0.40, a = 1 },
        rankFont = "Fonts\\ARIALN.TTF",
        rankFontSize = 8,
        iconSize = 16,
        padding = 2,
        showShadow = true,
        shadowColor = { r = 0, g = 0, b = 0, a = 0.6 },
        shadowOffset = 1,
        glowOnHover = true,
        glowColor = { r = 0.20, g = 0.80, b = 0.20, a = 0.25 },
        barStyle = "textured",
        borderStyle = "thin",
        borderColor = { r = 0.12, g = 0.40, b = 0.12, a = 0.35 },
        iconStyle = "square",
        valuePosition = "right",
        textShadow = true,
        classColorBg = false,
    },

    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.02, g = 0.06, b = 0.02, a = 0.95 },
        borderColor = { r = 0.15, g = 0.60, b = 0.15, a = 0.7 },
        headerFont = "Fonts\\ARIALN.TTF",
        headerFontSize = 12,
        headerFontFlags = "OUTLINE",
        font = "Fonts\\ARIALN.TTF",
        fontSize = 10,
        fontFlags = "",
        padding = 10,
    },

    scrollbar = {
        width = 4,
        backgroundColor = { r = 0.02, g = 0.06, b = 0.02, a = 0.5 },
        thumbColor = { r = 0.15, g = 0.50, b = 0.15, a = 0.7 },
        thumbHoverColor = { r = 0.25, g = 0.75, b = 0.25, a = 0.9 },
    },

    button = {
        backgroundColor = { r = 0.04, g = 0.10, b = 0.04, a = 0.8 },
        hoverColor = { r = 0.06, g = 0.18, b = 0.06, a = 0.9 },
        pressedColor = { r = 0.02, g = 0.06, b = 0.02, a = 0.7 },
        font = "Fonts\\ARIALN.TTF",
        fontSize = 10,
        fontFlags = "OUTLINE",
    },

    graph = {
        backgroundColor = { r = 0.01, g = 0.04, b = 0.01, a = 0.85 },
        gridColor = { r = 0.08, g = 0.25, b = 0.08, a = 0.4 },
        lineWidth = 2,
        damageColor = { r = 0.90, g = 0.25, b = 0.25, a = 1 },
        healingColor = { r = 0.25, g = 0.95, b = 0.40, a = 1 },
        legendFont = "Fonts\\ARIALN.TTF",
        legendFontSize = 9,
    },
}

-- Minimal: ultra clean, almost invisible
Skins.list["Minimal"] = {
    name = "Minimal",
    description = "Ultra-clean minimalist design with thin borders",

    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.04, g = 0.04, b = 0.04, a = 0.80 },
        border = TEXTURE_PATH .. "border_simple",
        borderColor = { r = 0.22, g = 0.22, b = 0.22, a = 0.5 },
        borderSize = 1,
        borderStyle = "thin",
        inset = 1,
        cornerRadius = 0,
    },

    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.06, g = 0.06, b = 0.06, a = 0.90 },
        height = 18,
        font = "Fonts\\ARIALN.TTF",
        fontSize = 9,
        fontFlags = "",
        fontColor = { r = 0.70, g = 0.70, b = 0.70, a = 1 },
        style = "flat",
        accentColor = { r = 0.40, g = 0.40, b = 0.40, a = 0.3 },
        accentHeight = 1,
    },

    bar = {
        texture = "EDM Flat",
        fallbackTexture = "Interface\\TargetingFrame\\UI-StatusBar",
        height = 15,
        spacing = 0,
        backgroundColor = { r = 0.06, g = 0.06, b = 0.06, a = 0.70 },
        font = "Fonts\\ARIALN.TTF",
        fontSize = 10,
        fontFlags = "",
        fontColor = { r = 0.85, g = 0.85, b = 0.85, a = 1 },
        rankFont = "Fonts\\ARIALN.TTF",
        rankFontSize = 8,
        iconSize = 14,
        padding = 2,
        showShadow = false,
        shadowColor = { r = 0, g = 0, b = 0, a = 0 },
        shadowOffset = 0,
        glowOnHover = false,
        glowColor = { r = 0.5, g = 0.5, b = 0.5, a = 0.10 },
        barStyle = "flat",
        borderStyle = "none",
        borderColor = { r = 0.15, g = 0.15, b = 0.15, a = 0.2 },
        iconStyle = "square",
        valuePosition = "right",
        textShadow = false,
        classColorBg = false,
    },

    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.04, g = 0.04, b = 0.04, a = 0.92 },
        borderColor = { r = 0.20, g = 0.20, b = 0.20, a = 0.6 },
        headerFont = "Fonts\\ARIALN.TTF",
        headerFontSize = 11,
        headerFontFlags = "",
        font = "Fonts\\ARIALN.TTF",
        fontSize = 10,
        fontFlags = "",
        padding = 10,
    },

    scrollbar = {
        width = 3,
        backgroundColor = { r = 0.06, g = 0.06, b = 0.06, a = 0.4 },
        thumbColor = { r = 0.30, g = 0.30, b = 0.30, a = 0.5 },
        thumbHoverColor = { r = 0.45, g = 0.45, b = 0.45, a = 0.7 },
    },

    button = {
        backgroundColor = { r = 0.08, g = 0.08, b = 0.08, a = 0.6 },
        hoverColor = { r = 0.14, g = 0.14, b = 0.14, a = 0.8 },
        pressedColor = { r = 0.04, g = 0.04, b = 0.04, a = 0.5 },
        font = "Fonts\\ARIALN.TTF",
        fontSize = 9,
        fontFlags = "",
    },

    graph = {
        backgroundColor = { r = 0.03, g = 0.03, b = 0.03, a = 0.80 },
        gridColor = { r = 0.15, g = 0.15, b = 0.15, a = 0.3 },
        lineWidth = 1.5,
        damageColor = { r = 0.85, g = 0.30, b = 0.30, a = 0.9 },
        healingColor = { r = 0.30, g = 0.85, b = 0.45, a = 0.9 },
        legendFont = "Fonts\\ARIALN.TTF",
        legendFontSize = 9,
    },
}

-- Royal: luxurious gold and deep blue
Skins.list["Royal"] = {
    name = "Royal",
    description = "Luxurious gold and deep royal blue theme",
    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.04, g = 0.04, b = 0.12, a = 0.96 },
        border = TEXTURE_PATH .. "border_accent",
        borderColor = { r = 0.75, g = 0.60, b = 0.15, a = 0.9 },
        borderSize = 2, borderStyle = "thick", inset = 3,
    },
    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.06, g = 0.05, b = 0.18, a = 1 },
        height = 28, font = "Fonts\\MORPHEUS.TTF", fontSize = 15, fontFlags = "",
        fontColor = { r = 1.0, g = 0.85, b = 0.30, a = 1 },
        style = "gradient", accentColor = { r = 0.85, g = 0.65, b = 0.10, a = 0.8 }, accentHeight = 2,
        gradientStart = { r = 0.08, g = 0.06, b = 0.22, a = 1 },
        gradientEnd = { r = 0.04, g = 0.03, b = 0.12, a = 1 },
    },
    bar = {
        texture = "EDM Glossy", height = 22, spacing = 2,
        backgroundColor = { r = 0.03, g = 0.02, b = 0.08, a = 0.85 },
        font = "Fonts\\MORPHEUS.TTF", fontSize = 12, fontFlags = "",
        fontColor = { r = 1.0, g = 0.92, b = 0.70, a = 1 },
        rankFont = "Fonts\\MORPHEUS.TTF", rankFontSize = 10, iconSize = 20, padding = 4,
        showShadow = true, shadowColor = { r = 0.3, g = 0.2, b = 0, a = 0.5 }, shadowOffset = 1,
        glowOnHover = true, glowColor = { r = 1.0, g = 0.80, b = 0.20, a = 0.25 },
        barStyle = "glossy", borderStyle = "accent",
        borderColor = { r = 0.65, g = 0.50, b = 0.10, a = 0.4 },
        textShadow = true, classColorBg = false,
    },
    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.04, g = 0.03, b = 0.12, a = 0.97 },
        borderColor = { r = 0.75, g = 0.60, b = 0.15, a = 0.9 },
        headerFont = "Fonts\\MORPHEUS.TTF", headerFontSize = 14, headerFontFlags = "",
        font = "Fonts\\FRIZQT__.TTF", fontSize = 11, fontFlags = "", padding = 14,
    },
    scrollbar = { width = 7, backgroundColor = { r = 0.04, g = 0.03, b = 0.10, a = 0.6 },
        thumbColor = { r = 0.65, g = 0.50, b = 0.15, a = 0.8 }, thumbHoverColor = { r = 0.85, g = 0.65, b = 0.20, a = 1 } },
    button = { backgroundColor = { r = 0.08, g = 0.06, b = 0.20, a = 0.9 },
        hoverColor = { r = 0.14, g = 0.10, b = 0.30, a = 1 }, pressedColor = { r = 0.04, g = 0.03, b = 0.12, a = 0.8 },
        font = "Fonts\\MORPHEUS.TTF", fontSize = 11, fontFlags = "" },
    graph = { backgroundColor = { r = 0.03, g = 0.02, b = 0.08, a = 0.9 },
        gridColor = { r = 0.25, g = 0.20, b = 0.10, a = 0.3 }, lineWidth = 2.5,
        damageColor = { r = 0.90, g = 0.30, b = 0.15, a = 1 }, healingColor = { r = 0.20, g = 0.85, b = 0.50, a = 1 } },
}

-- Blood: dark crimson, vampiric theme
Skins.list["Blood"] = {
    name = "Blood",
    description = "Dark crimson vampire theme with red accents",
    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.08, g = 0.02, b = 0.02, a = 0.95 },
        border = TEXTURE_PATH .. "border_accent",
        borderColor = { r = 0.60, g = 0.08, b = 0.08, a = 0.8 },
        borderSize = 2, borderStyle = "thick", inset = 2,
    },
    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.14, g = 0.02, b = 0.02, a = 1 },
        height = 24, font = "Fonts\\SKURRI.TTF", fontSize = 13, fontFlags = "OUTLINE",
        fontColor = { r = 1.0, g = 0.30, b = 0.30, a = 1 },
        style = "gradient", accentColor = { r = 0.80, g = 0.10, b = 0.10, a = 0.9 }, accentHeight = 2,
        gradientStart = { r = 0.22, g = 0.04, b = 0.04, a = 1 },
        gradientEnd = { r = 0.08, g = 0.01, b = 0.01, a = 1 },
    },
    bar = {
        texture = "EDM Gradient", height = 20, spacing = 1,
        backgroundColor = { r = 0.06, g = 0.01, b = 0.01, a = 0.90 },
        font = "Fonts\\FRIZQT__.TTF", fontSize = 11, fontFlags = "OUTLINE",
        fontColor = { r = 1.0, g = 0.85, b = 0.85, a = 1 },
        rankFont = "Fonts\\FRIZQT__.TTF", rankFontSize = 9, iconSize = 18, padding = 3,
        showShadow = true, shadowColor = { r = 0.4, g = 0, b = 0, a = 0.6 }, shadowOffset = 1,
        glowOnHover = true, glowColor = { r = 0.80, g = 0.10, b = 0.10, a = 0.30 },
        barStyle = "gradient", borderStyle = "accent",
        borderColor = { r = 0.50, g = 0.06, b = 0.06, a = 0.5 },
        textShadow = true, classColorBg = false,
    },
    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.08, g = 0.02, b = 0.02, a = 0.97 },
        borderColor = { r = 0.60, g = 0.10, b = 0.10, a = 0.9 },
        headerFont = "Fonts\\SKURRI.TTF", headerFontSize = 13, headerFontFlags = "OUTLINE",
        font = "Fonts\\FRIZQT__.TTF", fontSize = 11, fontFlags = "", padding = 12,
    },
    scrollbar = { width = 6, backgroundColor = { r = 0.08, g = 0.02, b = 0.02, a = 0.6 },
        thumbColor = { r = 0.50, g = 0.08, b = 0.08, a = 0.8 }, thumbHoverColor = { r = 0.70, g = 0.15, b = 0.15, a = 1 } },
    button = { backgroundColor = { r = 0.16, g = 0.03, b = 0.03, a = 0.9 },
        hoverColor = { r = 0.28, g = 0.06, b = 0.06, a = 1 }, pressedColor = { r = 0.08, g = 0.01, b = 0.01, a = 0.8 },
        font = "Fonts\\FRIZQT__.TTF", fontSize = 10, fontFlags = "OUTLINE" },
    graph = { backgroundColor = { r = 0.06, g = 0.01, b = 0.01, a = 0.9 },
        gridColor = { r = 0.25, g = 0.06, b = 0.06, a = 0.35 }, lineWidth = 2.5,
        damageColor = { r = 1.0, g = 0.20, b = 0.20, a = 1 }, healingColor = { r = 0.30, g = 0.90, b = 0.40, a = 1 } },
}

-- Ocean: deep sea teal, calming tones
Skins.list["Ocean"] = {
    name = "Ocean",
    description = "Deep sea teal and aqua calming theme",
    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.02, g = 0.06, b = 0.08, a = 0.94 },
        border = "Interface\\Buttons\\WHITE8X8",
        borderColor = { r = 0.10, g = 0.40, b = 0.45, a = 0.7 },
        borderSize = 1, borderStyle = "thin", inset = 2,
    },
    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.03, g = 0.10, b = 0.12, a = 1 },
        height = 22, font = "Fonts\\ARIALN.TTF", fontSize = 11, fontFlags = "OUTLINE",
        fontColor = { r = 0.60, g = 0.95, b = 0.95, a = 1 },
        style = "gradient", accentColor = { r = 0.15, g = 0.65, b = 0.70, a = 0.6 }, accentHeight = 1,
        gradientStart = { r = 0.04, g = 0.14, b = 0.16, a = 1 },
        gradientEnd = { r = 0.02, g = 0.06, b = 0.08, a = 1 },
    },
    bar = {
        texture = "EDM Smooth", height = 18, spacing = 1,
        backgroundColor = { r = 0.02, g = 0.04, b = 0.05, a = 0.85 },
        font = "Fonts\\ARIALN.TTF", fontSize = 11, fontFlags = "OUTLINE",
        fontColor = { r = 0.80, g = 0.95, b = 0.95, a = 1 },
        rankFont = "Fonts\\ARIALN.TTF", rankFontSize = 9, iconSize = 16, padding = 2,
        showShadow = false, shadowColor = { r = 0, g = 0, b = 0, a = 0.3 }, shadowOffset = 1,
        glowOnHover = true, glowColor = { r = 0.15, g = 0.65, b = 0.70, a = 0.20 },
        barStyle = "flat", borderStyle = "none",
        borderColor = { r = 0.10, g = 0.35, b = 0.40, a = 0.2 },
        textShadow = true, classColorBg = false,
    },
    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.02, g = 0.06, b = 0.08, a = 0.96 },
        borderColor = { r = 0.12, g = 0.45, b = 0.50, a = 0.8 },
        headerFont = "Fonts\\ARIALN.TTF", headerFontSize = 12, headerFontFlags = "OUTLINE",
        font = "Fonts\\ARIALN.TTF", fontSize = 10, fontFlags = "", padding = 12,
    },
    scrollbar = { width = 5, backgroundColor = { r = 0.02, g = 0.06, b = 0.07, a = 0.5 },
        thumbColor = { r = 0.12, g = 0.45, b = 0.50, a = 0.7 }, thumbHoverColor = { r = 0.20, g = 0.60, b = 0.65, a = 0.9 } },
    button = { backgroundColor = { r = 0.03, g = 0.10, b = 0.12, a = 0.8 },
        hoverColor = { r = 0.05, g = 0.18, b = 0.20, a = 0.9 }, pressedColor = { r = 0.02, g = 0.06, b = 0.08, a = 0.7 },
        font = "Fonts\\ARIALN.TTF", fontSize = 10, fontFlags = "OUTLINE" },
    graph = { backgroundColor = { r = 0.02, g = 0.05, b = 0.06, a = 0.88 },
        gridColor = { r = 0.08, g = 0.22, b = 0.25, a = 0.35 }, lineWidth = 2,
        damageColor = { r = 0.90, g = 0.35, b = 0.25, a = 1 }, healingColor = { r = 0.20, g = 0.90, b = 0.70, a = 1 } },
}

-- Arcane: magical purple and pink sparkle
Skins.list["Arcane"] = {
    name = "Arcane",
    description = "Magical purple and pink arcane energy theme",
    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.08, g = 0.03, b = 0.12, a = 0.93 },
        border = TEXTURE_PATH .. "border_glow",
        borderColor = { r = 0.70, g = 0.30, b = 0.90, a = 0.6 },
        borderSize = 3, borderStyle = "glow", inset = 3,
    },
    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.12, g = 0.04, b = 0.18, a = 1 },
        height = 24, font = "Fonts\\FRIZQT__.TTF", fontSize = 12, fontFlags = "OUTLINE",
        fontColor = { r = 0.90, g = 0.65, b = 1.0, a = 1 },
        style = "gradient", accentColor = { r = 0.80, g = 0.40, b = 1.0, a = 0.7 }, accentHeight = 2,
        gradientStart = { r = 0.18, g = 0.06, b = 0.28, a = 1 },
        gradientEnd = { r = 0.08, g = 0.03, b = 0.12, a = 1 },
    },
    bar = {
        texture = "EDM Serenity", height = 19, spacing = 2,
        backgroundColor = { r = 0.05, g = 0.02, b = 0.08, a = 0.80 },
        font = "Fonts\\FRIZQT__.TTF", fontSize = 11, fontFlags = "OUTLINE",
        fontColor = { r = 0.92, g = 0.80, b = 1.0, a = 1 },
        rankFont = "Fonts\\FRIZQT__.TTF", rankFontSize = 9, iconSize = 18, padding = 3,
        showShadow = true, shadowColor = { r = 0.2, g = 0, b = 0.3, a = 0.5 }, shadowOffset = 1,
        glowOnHover = true, glowColor = { r = 0.70, g = 0.30, b = 1.0, a = 0.30 },
        barStyle = "gradient", borderStyle = "thin",
        borderColor = { r = 0.55, g = 0.25, b = 0.75, a = 0.3 },
        textShadow = true, classColorBg = false,
    },
    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.08, g = 0.03, b = 0.12, a = 0.96 },
        borderColor = { r = 0.65, g = 0.30, b = 0.85, a = 0.8 },
        headerFont = "Fonts\\FRIZQT__.TTF", headerFontSize = 13, headerFontFlags = "OUTLINE",
        font = "Fonts\\FRIZQT__.TTF", fontSize = 10, fontFlags = "", padding = 12,
    },
    scrollbar = { width = 6, backgroundColor = { r = 0.06, g = 0.02, b = 0.10, a = 0.5 },
        thumbColor = { r = 0.55, g = 0.25, b = 0.75, a = 0.7 }, thumbHoverColor = { r = 0.75, g = 0.40, b = 0.95, a = 0.9 } },
    button = { backgroundColor = { r = 0.12, g = 0.04, b = 0.18, a = 0.8 },
        hoverColor = { r = 0.20, g = 0.08, b = 0.30, a = 0.9 }, pressedColor = { r = 0.06, g = 0.02, b = 0.10, a = 0.7 },
        font = "Fonts\\FRIZQT__.TTF", fontSize = 10, fontFlags = "OUTLINE" },
    graph = { backgroundColor = { r = 0.05, g = 0.02, b = 0.08, a = 0.88 },
        gridColor = { r = 0.20, g = 0.10, b = 0.30, a = 0.35 }, lineWidth = 2.5,
        damageColor = { r = 0.95, g = 0.30, b = 0.55, a = 1 }, healingColor = { r = 0.40, g = 0.90, b = 0.65, a = 1 } },
}

-- Shadow: ultra dark, subtle gray highlights
Skins.list["Shadow"] = {
    name = "Shadow",
    description = "Ultra dark stealth theme with gray highlights",
    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.02, g = 0.02, b = 0.02, a = 0.97 },
        border = "Interface\\Buttons\\WHITE8X8",
        borderColor = { r = 0.12, g = 0.12, b = 0.12, a = 0.8 },
        borderSize = 1, borderStyle = "thin", inset = 1,
    },
    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.04, g = 0.04, b = 0.04, a = 1 },
        height = 20, font = "Fonts\\ARIALN.TTF", fontSize = 10, fontFlags = "OUTLINE",
        fontColor = { r = 0.55, g = 0.55, b = 0.55, a = 1 },
        style = "flat", accentColor = { r = 0.25, g = 0.25, b = 0.25, a = 0.5 }, accentHeight = 1,
    },
    bar = {
        texture = "EDM Flat", height = 16, spacing = 0,
        backgroundColor = { r = 0.03, g = 0.03, b = 0.03, a = 0.95 },
        font = "Fonts\\ARIALN.TTF", fontSize = 10, fontFlags = "OUTLINE",
        fontColor = { r = 0.65, g = 0.65, b = 0.65, a = 1 },
        rankFont = "Fonts\\ARIALN.TTF", rankFontSize = 8, iconSize = 14, padding = 2,
        showShadow = false, shadowColor = { r = 0, g = 0, b = 0, a = 0 }, shadowOffset = 0,
        glowOnHover = true, glowColor = { r = 0.30, g = 0.30, b = 0.30, a = 0.15 },
        barStyle = "flat", borderStyle = "none",
        borderColor = { r = 0.10, g = 0.10, b = 0.10, a = 0.2 },
        textShadow = false, classColorBg = true,
    },
    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.02, g = 0.02, b = 0.02, a = 0.98 },
        borderColor = { r = 0.15, g = 0.15, b = 0.15, a = 0.8 },
        headerFont = "Fonts\\ARIALN.TTF", headerFontSize = 11, headerFontFlags = "OUTLINE",
        font = "Fonts\\ARIALN.TTF", fontSize = 10, fontFlags = "", padding = 10,
    },
    scrollbar = { width = 3, backgroundColor = { r = 0.02, g = 0.02, b = 0.02, a = 0.5 },
        thumbColor = { r = 0.18, g = 0.18, b = 0.18, a = 0.7 }, thumbHoverColor = { r = 0.30, g = 0.30, b = 0.30, a = 0.9 } },
    button = { backgroundColor = { r = 0.05, g = 0.05, b = 0.05, a = 0.9 },
        hoverColor = { r = 0.10, g = 0.10, b = 0.10, a = 1 }, pressedColor = { r = 0.02, g = 0.02, b = 0.02, a = 0.8 },
        font = "Fonts\\ARIALN.TTF", fontSize = 9, fontFlags = "OUTLINE" },
    graph = { backgroundColor = { r = 0.01, g = 0.01, b = 0.01, a = 0.95 },
        gridColor = { r = 0.10, g = 0.10, b = 0.10, a = 0.3 }, lineWidth = 1.5,
        damageColor = { r = 0.70, g = 0.25, b = 0.25, a = 1 }, healingColor = { r = 0.25, g = 0.70, b = 0.40, a = 1 } },
}

-- Nature: earthy greens and browns, organic feel
Skins.list["Nature"] = {
    name = "Nature",
    description = "Earthy greens and warm browns organic theme",
    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.04, g = 0.06, b = 0.03, a = 0.94 },
        border = TEXTURE_PATH .. "border_simple",
        borderColor = { r = 0.30, g = 0.40, b = 0.15, a = 0.7 },
        borderSize = 1, borderStyle = "thin", inset = 2,
    },
    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.06, g = 0.10, b = 0.04, a = 1 },
        height = 24, font = "Fonts\\FRIZQT__.TTF", fontSize = 11, fontFlags = "OUTLINE",
        fontColor = { r = 0.80, g = 0.90, b = 0.55, a = 1 },
        style = "gradient", accentColor = { r = 0.45, g = 0.60, b = 0.20, a = 0.6 }, accentHeight = 2,
        gradientStart = { r = 0.10, g = 0.14, b = 0.06, a = 1 },
        gradientEnd = { r = 0.04, g = 0.06, b = 0.03, a = 1 },
    },
    bar = {
        texture = "EDM Smooth", height = 19, spacing = 1,
        backgroundColor = { r = 0.03, g = 0.04, b = 0.02, a = 0.85 },
        font = "Fonts\\FRIZQT__.TTF", fontSize = 11, fontFlags = "OUTLINE",
        fontColor = { r = 0.88, g = 0.95, b = 0.75, a = 1 },
        rankFont = "Fonts\\FRIZQT__.TTF", rankFontSize = 9, iconSize = 17, padding = 3,
        showShadow = true, shadowColor = { r = 0, g = 0, b = 0, a = 0.4 }, shadowOffset = 1,
        glowOnHover = true, glowColor = { r = 0.40, g = 0.55, b = 0.15, a = 0.20 },
        barStyle = "flat", borderStyle = "thin",
        borderColor = { r = 0.25, g = 0.35, b = 0.12, a = 0.3 },
        textShadow = true, classColorBg = false,
    },
    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.04, g = 0.06, b = 0.03, a = 0.95 },
        borderColor = { r = 0.30, g = 0.40, b = 0.15, a = 0.7 },
        headerFont = "Fonts\\FRIZQT__.TTF", headerFontSize = 12, headerFontFlags = "OUTLINE",
        font = "Fonts\\FRIZQT__.TTF", fontSize = 10, fontFlags = "", padding = 12,
    },
    scrollbar = { width = 5, backgroundColor = { r = 0.04, g = 0.06, b = 0.03, a = 0.5 },
        thumbColor = { r = 0.30, g = 0.40, b = 0.15, a = 0.7 }, thumbHoverColor = { r = 0.45, g = 0.55, b = 0.25, a = 0.9 } },
    button = { backgroundColor = { r = 0.06, g = 0.10, b = 0.04, a = 0.8 },
        hoverColor = { r = 0.10, g = 0.16, b = 0.06, a = 0.9 }, pressedColor = { r = 0.03, g = 0.06, b = 0.02, a = 0.7 },
        font = "Fonts\\FRIZQT__.TTF", fontSize = 10, fontFlags = "OUTLINE" },
    graph = { backgroundColor = { r = 0.03, g = 0.04, b = 0.02, a = 0.88 },
        gridColor = { r = 0.15, g = 0.22, b = 0.08, a = 0.35 }, lineWidth = 2,
        damageColor = { r = 0.90, g = 0.40, b = 0.15, a = 1 }, healingColor = { r = 0.30, g = 0.95, b = 0.35, a = 1 } },
}

-- Light: bright white theme for light-mode fans
Skins.list["Light"] = {
    name = "Light",
    description = "Bright white and light gray clean theme",
    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.88, g = 0.88, b = 0.90, a = 0.92 },
        border = "Interface\\Buttons\\WHITE8X8",
        borderColor = { r = 0.65, g = 0.65, b = 0.70, a = 0.8 },
        borderSize = 1, borderStyle = "thin", inset = 2,
    },
    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.25, g = 0.35, b = 0.55, a = 0.95 },
        height = 22, font = "Fonts\\ARIALN.TTF", fontSize = 11, fontFlags = "OUTLINE",
        fontColor = { r = 1.0, g = 1.0, b = 1.0, a = 1 },
        style = "flat", accentColor = { r = 0.30, g = 0.50, b = 0.80, a = 0.8 }, accentHeight = 2,
    },
    bar = {
        texture = "EDM Flat", height = 18, spacing = 1,
        backgroundColor = { r = 0.78, g = 0.78, b = 0.80, a = 0.75 },
        font = "Fonts\\ARIALN.TTF", fontSize = 11, fontFlags = "OUTLINE",
        fontColor = { r = 0.10, g = 0.10, b = 0.12, a = 1 },
        rankFont = "Fonts\\ARIALN.TTF", rankFontSize = 9, iconSize = 16, padding = 2,
        showShadow = false, shadowColor = { r = 1, g = 1, b = 1, a = 0.3 }, shadowOffset = 1,
        glowOnHover = true, glowColor = { r = 0.25, g = 0.40, b = 0.70, a = 0.15 },
        barStyle = "flat", borderStyle = "thin",
        borderColor = { r = 0.60, g = 0.60, b = 0.65, a = 0.3 },
        textShadow = false, classColorBg = false,
    },
    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.92, g = 0.92, b = 0.94, a = 0.97 },
        borderColor = { r = 0.60, g = 0.60, b = 0.65, a = 0.8 },
        headerFont = "Fonts\\ARIALN.TTF", headerFontSize = 12, headerFontFlags = "OUTLINE",
        font = "Fonts\\ARIALN.TTF", fontSize = 10, fontFlags = "", padding = 12,
    },
    scrollbar = { width = 5, backgroundColor = { r = 0.80, g = 0.80, b = 0.82, a = 0.5 },
        thumbColor = { r = 0.50, g = 0.50, b = 0.55, a = 0.7 }, thumbHoverColor = { r = 0.35, g = 0.45, b = 0.65, a = 0.9 } },
    button = { backgroundColor = { r = 0.30, g = 0.40, b = 0.60, a = 0.8 },
        hoverColor = { r = 0.35, g = 0.48, b = 0.72, a = 0.9 }, pressedColor = { r = 0.22, g = 0.32, b = 0.50, a = 0.7 },
        font = "Fonts\\ARIALN.TTF", fontSize = 10, fontFlags = "OUTLINE" },
    graph = { backgroundColor = { r = 0.85, g = 0.85, b = 0.87, a = 0.90 },
        gridColor = { r = 0.70, g = 0.70, b = 0.72, a = 0.4 }, lineWidth = 2,
        damageColor = { r = 0.85, g = 0.25, b = 0.25, a = 1 }, healingColor = { r = 0.20, g = 0.70, b = 0.35, a = 1 } },
}

-- Copper: steampunk warm copper and brass
Skins.list["Copper"] = {
    name = "Copper",
    description = "Steampunk warm copper and brass tones",
    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.08, g = 0.06, b = 0.04, a = 0.95 },
        border = TEXTURE_PATH .. "border_accent",
        borderColor = { r = 0.65, g = 0.45, b = 0.25, a = 0.8 },
        borderSize = 2, borderStyle = "thick", inset = 2,
    },
    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.14, g = 0.10, b = 0.06, a = 1 },
        height = 24, font = "Fonts\\FRIZQT__.TTF", fontSize = 12, fontFlags = "OUTLINE",
        fontColor = { r = 0.95, g = 0.75, b = 0.45, a = 1 },
        style = "gradient", accentColor = { r = 0.70, g = 0.50, b = 0.25, a = 0.7 }, accentHeight = 2,
        gradientStart = { r = 0.20, g = 0.14, b = 0.08, a = 1 },
        gradientEnd = { r = 0.08, g = 0.06, b = 0.04, a = 1 },
    },
    bar = {
        texture = "EDM Modern", height = 19, spacing = 1,
        backgroundColor = { r = 0.06, g = 0.04, b = 0.02, a = 0.85 },
        font = "Fonts\\FRIZQT__.TTF", fontSize = 11, fontFlags = "OUTLINE",
        fontColor = { r = 0.95, g = 0.82, b = 0.60, a = 1 },
        rankFont = "Fonts\\FRIZQT__.TTF", rankFontSize = 9, iconSize = 17, padding = 3,
        showShadow = true, shadowColor = { r = 0.2, g = 0.1, b = 0, a = 0.5 }, shadowOffset = 1,
        glowOnHover = true, glowColor = { r = 0.70, g = 0.50, b = 0.25, a = 0.20 },
        barStyle = "textured", borderStyle = "accent",
        borderColor = { r = 0.55, g = 0.38, b = 0.18, a = 0.4 },
        textShadow = true, classColorBg = false,
    },
    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.08, g = 0.06, b = 0.04, a = 0.96 },
        borderColor = { r = 0.60, g = 0.42, b = 0.22, a = 0.8 },
        headerFont = "Fonts\\FRIZQT__.TTF", headerFontSize = 13, headerFontFlags = "OUTLINE",
        font = "Fonts\\FRIZQT__.TTF", fontSize = 10, fontFlags = "", padding = 12,
    },
    scrollbar = { width = 6, backgroundColor = { r = 0.08, g = 0.06, b = 0.04, a = 0.5 },
        thumbColor = { r = 0.55, g = 0.38, b = 0.20, a = 0.8 }, thumbHoverColor = { r = 0.70, g = 0.50, b = 0.28, a = 1 } },
    button = { backgroundColor = { r = 0.14, g = 0.10, b = 0.06, a = 0.85 },
        hoverColor = { r = 0.22, g = 0.16, b = 0.09, a = 0.95 }, pressedColor = { r = 0.08, g = 0.06, b = 0.03, a = 0.75 },
        font = "Fonts\\FRIZQT__.TTF", fontSize = 10, fontFlags = "OUTLINE" },
    graph = { backgroundColor = { r = 0.06, g = 0.04, b = 0.02, a = 0.90 },
        gridColor = { r = 0.25, g = 0.18, b = 0.10, a = 0.35 }, lineWidth = 2,
        damageColor = { r = 0.90, g = 0.50, b = 0.15, a = 1 }, healingColor = { r = 0.35, g = 0.85, b = 0.45, a = 1 } },
}

-- Holo: holographic iridescent, shifting colors
Skins.list["Holo"] = {
    name = "Holo",
    description = "Holographic iridescent shifting color theme",
    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.04, g = 0.04, b = 0.06, a = 0.90 },
        border = TEXTURE_PATH .. "border_glow",
        borderColor = { r = 0.50, g = 0.70, b = 0.90, a = 0.5 },
        borderSize = 3, borderStyle = "glow", inset = 3,
    },
    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.06, g = 0.06, b = 0.10, a = 0.95 },
        height = 22, font = "Fonts\\ARIALN.TTF", fontSize = 11, fontFlags = "OUTLINE",
        fontColor = { r = 0.80, g = 0.90, b = 1.0, a = 1 },
        style = "gradient", accentColor = { r = 0.60, g = 0.80, b = 1.0, a = 0.5 }, accentHeight = 1,
        gradientStart = { r = 0.10, g = 0.08, b = 0.16, a = 0.95 },
        gradientEnd = { r = 0.04, g = 0.06, b = 0.10, a = 0.95 },
    },
    bar = {
        texture = "EDM Skyline", height = 17, spacing = 1,
        backgroundColor = { r = 0.03, g = 0.03, b = 0.05, a = 0.80 },
        font = "Fonts\\ARIALN.TTF", fontSize = 10, fontFlags = "OUTLINE",
        fontColor = { r = 0.85, g = 0.92, b = 1.0, a = 1 },
        rankFont = "Fonts\\ARIALN.TTF", rankFontSize = 8, iconSize = 15, padding = 2,
        showShadow = false, shadowColor = { r = 0, g = 0, b = 0, a = 0.2 }, shadowOffset = 1,
        glowOnHover = true, glowColor = { r = 0.50, g = 0.70, b = 1.0, a = 0.20 },
        barStyle = "flat", borderStyle = "thin",
        borderColor = { r = 0.40, g = 0.55, b = 0.75, a = 0.2 },
        textShadow = true, classColorBg = true,
    },
    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.04, g = 0.04, b = 0.08, a = 0.95 },
        borderColor = { r = 0.50, g = 0.65, b = 0.85, a = 0.7 },
        headerFont = "Fonts\\ARIALN.TTF", headerFontSize = 12, headerFontFlags = "OUTLINE",
        font = "Fonts\\ARIALN.TTF", fontSize = 10, fontFlags = "", padding = 10,
    },
    scrollbar = { width = 4, backgroundColor = { r = 0.04, g = 0.04, b = 0.06, a = 0.5 },
        thumbColor = { r = 0.40, g = 0.55, b = 0.75, a = 0.6 }, thumbHoverColor = { r = 0.55, g = 0.70, b = 0.90, a = 0.85 } },
    button = { backgroundColor = { r = 0.06, g = 0.06, b = 0.12, a = 0.8 },
        hoverColor = { r = 0.10, g = 0.12, b = 0.20, a = 0.9 }, pressedColor = { r = 0.03, g = 0.04, b = 0.08, a = 0.7 },
        font = "Fonts\\ARIALN.TTF", fontSize = 10, fontFlags = "OUTLINE" },
    graph = { backgroundColor = { r = 0.03, g = 0.03, b = 0.05, a = 0.85 },
        gridColor = { r = 0.18, g = 0.22, b = 0.30, a = 0.3 }, lineWidth = 2,
        damageColor = { r = 0.95, g = 0.40, b = 0.55, a = 1 }, healingColor = { r = 0.40, g = 0.95, b = 0.70, a = 1 } },
}

-- Warcraft: classic RTS style, bold gold and stone
Skins.list["Warcraft"] = {
    name = "Warcraft",
    description = "Classic Warcraft RTS bold gold and stone theme",
    window = {
        background = "Interface\\DialogFrame\\UI-DialogBox-Background",
        backgroundColor = { r = 0.0, g = 0.0, b = 0.0, a = 0.85 },
        border = "Interface\\Tooltips\\UI-Tooltip-Border",
        borderColor = { r = 1, g = 1, b = 1, a = 1 },
        borderSize = 12, borderStyle = "thick", inset = 4,
    },
    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.15, g = 0.12, b = 0.06, a = 1 },
        height = 30, font = "Fonts\\MORPHEUS.TTF", fontSize = 16, fontFlags = "",
        fontColor = { r = 1.0, g = 0.82, b = 0.0, a = 1 },
        style = "flat", accentColor = { r = 0.80, g = 0.62, b = 0.10, a = 1 }, accentHeight = 3,
    },
    bar = {
        texture = "Interface\\TargetingFrame\\UI-StatusBar", height = 20, spacing = 2,
        backgroundColor = { r = 0.05, g = 0.04, b = 0.02, a = 0.75 },
        font = "Fonts\\MORPHEUS.TTF", fontSize = 12, fontFlags = "",
        fontColor = { r = 1.0, g = 0.95, b = 0.80, a = 1 },
        rankFont = "Fonts\\MORPHEUS.TTF", rankFontSize = 10, iconSize = 18, padding = 3,
        showShadow = true, shadowColor = { r = 0, g = 0, b = 0, a = 0.7 }, shadowOffset = 1,
        glowOnHover = true, glowColor = { r = 0.90, g = 0.70, b = 0.15, a = 0.20 },
        barStyle = "textured", borderStyle = "thin",
        borderColor = { r = 0.45, g = 0.35, b = 0.15, a = 0.4 },
        textShadow = true, classColorBg = false,
    },
    tooltip = {
        background = "Interface\\Tooltips\\UI-Tooltip-Background",
        backgroundColor = { r = 0.0, g = 0.0, b = 0.0, a = 0.95 },
        borderColor = { r = 1, g = 1, b = 1, a = 1 },
        headerFont = "Fonts\\MORPHEUS.TTF", headerFontSize = 15, headerFontFlags = "",
        font = "Fonts\\FRIZQT__.TTF", fontSize = 11, fontFlags = "", padding = 14,
    },
    scrollbar = { width = 12, backgroundColor = { r = 0.08, g = 0.06, b = 0.03, a = 0.4 },
        thumbColor = { r = 0.50, g = 0.40, b = 0.20, a = 0.9 }, thumbHoverColor = { r = 0.70, g = 0.55, b = 0.25, a = 1 } },
    button = { backgroundColor = { r = 0.20, g = 0.16, b = 0.08, a = 0.9 },
        hoverColor = { r = 0.30, g = 0.24, b = 0.12, a = 1 }, pressedColor = { r = 0.12, g = 0.10, b = 0.05, a = 0.8 },
        font = "Fonts\\MORPHEUS.TTF", fontSize = 12, fontFlags = "" },
    graph = { backgroundColor = { r = 0.04, g = 0.03, b = 0.02, a = 0.90 },
        gridColor = { r = 0.22, g = 0.18, b = 0.10, a = 0.35 }, lineWidth = 2.5,
        damageColor = { r = 1.0, g = 0.25, b = 0.15, a = 1 }, healingColor = { r = 0.20, g = 0.90, b = 0.30, a = 1 } },
}

-- Pink: kawaii pastel pink and rose
Skins.list["Pink"] = {
    name = "Pink",
    description = "Kawaii pastel pink and rose theme",
    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.12, g = 0.06, b = 0.08, a = 0.93 },
        border = TEXTURE_PATH .. "border_glow",
        borderColor = { r = 0.90, g = 0.45, b = 0.60, a = 0.5 },
        borderSize = 2, borderStyle = "glow", inset = 2,
    },
    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.18, g = 0.08, b = 0.12, a = 1 },
        height = 22, font = "Fonts\\FRIZQT__.TTF", fontSize = 11, fontFlags = "OUTLINE",
        fontColor = { r = 1.0, g = 0.75, b = 0.85, a = 1 },
        style = "gradient", accentColor = { r = 0.95, g = 0.50, b = 0.65, a = 0.7 }, accentHeight = 2,
        gradientStart = { r = 0.25, g = 0.10, b = 0.16, a = 1 },
        gradientEnd = { r = 0.12, g = 0.06, b = 0.08, a = 1 },
    },
    bar = {
        texture = "EDM Glossy", height = 18, spacing = 2,
        backgroundColor = { r = 0.08, g = 0.04, b = 0.05, a = 0.80 },
        font = "Fonts\\FRIZQT__.TTF", fontSize = 11, fontFlags = "OUTLINE",
        fontColor = { r = 1.0, g = 0.88, b = 0.92, a = 1 },
        rankFont = "Fonts\\FRIZQT__.TTF", rankFontSize = 9, iconSize = 16, padding = 3,
        showShadow = true, shadowColor = { r = 0.2, g = 0, b = 0.05, a = 0.4 }, shadowOffset = 1,
        glowOnHover = true, glowColor = { r = 0.90, g = 0.45, b = 0.60, a = 0.25 },
        barStyle = "glossy", borderStyle = "thin",
        borderColor = { r = 0.70, g = 0.35, b = 0.48, a = 0.3 },
        textShadow = true, classColorBg = false,
    },
    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.12, g = 0.06, b = 0.08, a = 0.96 },
        borderColor = { r = 0.85, g = 0.42, b = 0.55, a = 0.8 },
        headerFont = "Fonts\\FRIZQT__.TTF", headerFontSize = 12, headerFontFlags = "OUTLINE",
        font = "Fonts\\FRIZQT__.TTF", fontSize = 10, fontFlags = "", padding = 12,
    },
    scrollbar = { width = 5, backgroundColor = { r = 0.10, g = 0.05, b = 0.06, a = 0.5 },
        thumbColor = { r = 0.75, g = 0.38, b = 0.50, a = 0.7 }, thumbHoverColor = { r = 0.90, g = 0.50, b = 0.65, a = 0.9 } },
    button = { backgroundColor = { r = 0.18, g = 0.08, b = 0.12, a = 0.85 },
        hoverColor = { r = 0.28, g = 0.12, b = 0.18, a = 0.95 }, pressedColor = { r = 0.10, g = 0.05, b = 0.07, a = 0.75 },
        font = "Fonts\\FRIZQT__.TTF", fontSize = 10, fontFlags = "OUTLINE" },
    graph = { backgroundColor = { r = 0.08, g = 0.04, b = 0.05, a = 0.88 },
        gridColor = { r = 0.30, g = 0.15, b = 0.20, a = 0.3 }, lineWidth = 2,
        damageColor = { r = 0.95, g = 0.35, b = 0.50, a = 1 }, healingColor = { r = 0.45, g = 0.90, b = 0.65, a = 1 } },
}

-- Edge Display: class-colored borders around dark bar interior
Skins.list["Edge Display"] = {
    name = "Edge Display",
    description = "Class-colored thin borders around dark bar interior — a unique outlined look",
    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.02, g = 0.02, b = 0.03, a = 0.96 },
        border = TEXTURE_PATH .. "border_simple",
        borderColor = { r = 0.25, g = 0.25, b = 0.35, a = 0.7 },
        borderSize = 1, borderStyle = "simple", inset = 1,
    },
    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.04, g = 0.04, b = 0.06, a = 1 },
        height = 20, font = "Fonts\\ARIALN.TTF", fontSize = 10, fontFlags = "OUTLINE",
        fontColor = { r = 0.60, g = 0.65, b = 0.75, a = 1 },
        style = "flat", accentColor = { r = 0.40, g = 0.50, b = 0.70, a = 0.5 }, accentHeight = 1,
    },
    bar = {
        texture = "Solid", height = 20, spacing = 2,
        -- The key: very dark (almost black) bar interior
        backgroundColor = { r = 0.01, g = 0.01, b = 0.02, a = 0.95 },
        font = "Fonts\\ARIALN.TTF", fontSize = 10, fontFlags = "OUTLINE",
        fontColor = { r = 0.75, g = 0.80, b = 0.90, a = 1 },
        rankFont = "Fonts\\ARIALN.TTF", rankFontSize = 8, iconSize = 16, padding = 4,
        showShadow = false,
        glowOnHover = true, glowColor = { r = 0.40, g = 0.50, b = 0.70, a = 0.20 },
        -- Edge Display unique: show borders, class-color bars but very low fill alpha
        barStyle = "flat", borderStyle = "edge",
        borderColor = { r = 0.50, g = 0.55, b = 0.70, a = 0.8 },
        textShadow = true, classColorBg = false,
        -- Special: thin fill + prominent border = "edge display" effect
        barFillAlpha = 0.15,           -- Very low bar fill = mostly transparent
        showBarBorder = true,          -- Prominent colored border
        barBorderThickness = 1.5,      -- Slightly thicker border for edge effect
        useClassColorBorder = true,    -- Border color matches class color
    },
    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.03, g = 0.03, b = 0.04, a = 0.96 },
        borderColor = { r = 0.30, g = 0.35, b = 0.50, a = 0.7 },
        headerFont = "Fonts\\ARIALN.TTF", headerFontSize = 11, headerFontFlags = "OUTLINE",
        font = "Fonts\\ARIALN.TTF", fontSize = 10, fontFlags = "", padding = 10,
    },
    scrollbar = { width = 4, backgroundColor = { r = 0.03, g = 0.03, b = 0.04, a = 0.4 },
        thumbColor = { r = 0.20, g = 0.25, b = 0.40, a = 0.6 }, thumbHoverColor = { r = 0.35, g = 0.40, b = 0.60, a = 0.8 } },
    button = { backgroundColor = { r = 0.04, g = 0.04, b = 0.06, a = 0.85 },
        hoverColor = { r = 0.10, g = 0.12, b = 0.18, a = 0.95 }, pressedColor = { r = 0.02, g = 0.02, b = 0.03, a = 0.75 },
        font = "Fonts\\ARIALN.TTF", fontSize = 10, fontFlags = "OUTLINE" },
    graph = { backgroundColor = { r = 0.02, g = 0.02, b = 0.03, a = 0.88 },
        gridColor = { r = 0.15, g = 0.18, b = 0.25, a = 0.25 }, lineWidth = 1.5,
        damageColor = { r = 0.70, g = 0.35, b = 0.35, a = 1 }, healingColor = { r = 0.35, g = 0.70, b = 0.50, a = 1 } },
}

-- Cyberpunk: neon edges, dark holographic feel
Skins.list["Cyberpunk"] = {
    name = "Cyberpunk",
    description = "Dark cyberpunk theme with hot neon accents and industrial edges",
    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.04, g = 0.02, b = 0.06, a = 0.95 },
        border = TEXTURE_PATH .. "border_glow",
        borderColor = { r = 1.0, g = 0.0, b = 0.60, a = 0.6 },
        borderSize = 2, borderStyle = "glow", inset = 2,
    },
    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.06, g = 0.02, b = 0.08, a = 1 },
        height = 22, font = "Fonts\\SKURRI.TTF", fontSize = 11, fontFlags = "OUTLINE",
        fontColor = { r = 1.0, g = 0.0, b = 0.65, a = 1 },
        style = "gradient", accentColor = { r = 0.0, g = 1.0, b = 0.80, a = 0.7 }, accentHeight = 2,
        gradientStart = { r = 0.10, g = 0.02, b = 0.12, a = 1 },
        gradientEnd = { r = 0.04, g = 0.02, b = 0.06, a = 1 },
    },
    bar = {
        texture = "EDM Skyline", height = 19, spacing = 2,
        backgroundColor = { r = 0.03, g = 0.01, b = 0.04, a = 0.90 },
        font = "Fonts\\SKURRI.TTF", fontSize = 11, fontFlags = "OUTLINE",
        fontColor = { r = 0.0, g = 1.0, b = 0.85, a = 1 },
        rankFont = "Fonts\\SKURRI.TTF", rankFontSize = 9, iconSize = 17, padding = 3,
        showShadow = true, shadowColor = { r = 1.0, g = 0, b = 0.4, a = 0.3 }, shadowOffset = 1,
        glowOnHover = true, glowColor = { r = 1.0, g = 0.0, b = 0.60, a = 0.30 },
        barStyle = "glossy", borderStyle = "thin",
        borderColor = { r = 0.0, g = 0.90, b = 0.70, a = 0.4 },
        textShadow = true, classColorBg = false,
    },
    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.04, g = 0.02, b = 0.06, a = 0.96 },
        borderColor = { r = 1.0, g = 0.0, b = 0.55, a = 0.8 },
        headerFont = "Fonts\\SKURRI.TTF", headerFontSize = 12, headerFontFlags = "OUTLINE",
        font = "Fonts\\FRIZQT__.TTF", fontSize = 10, fontFlags = "", padding = 12,
    },
    scrollbar = { width = 5, backgroundColor = { r = 0.04, g = 0.02, b = 0.06, a = 0.5 },
        thumbColor = { r = 0.80, g = 0.0, b = 0.50, a = 0.7 }, thumbHoverColor = { r = 1.0, g = 0.0, b = 0.65, a = 0.9 } },
    button = { backgroundColor = { r = 0.06, g = 0.02, b = 0.08, a = 0.85 },
        hoverColor = { r = 0.12, g = 0.04, b = 0.15, a = 0.95 }, pressedColor = { r = 0.03, g = 0.01, b = 0.04, a = 0.75 },
        font = "Fonts\\SKURRI.TTF", fontSize = 10, fontFlags = "OUTLINE" },
    graph = { backgroundColor = { r = 0.03, g = 0.01, b = 0.04, a = 0.88 },
        gridColor = { r = 0.0, g = 0.30, b = 0.25, a = 0.25 }, lineWidth = 2,
        damageColor = { r = 1.0, g = 0.0, b = 0.50, a = 1 }, healingColor = { r = 0.0, g = 1.0, b = 0.75, a = 1 } },
}

-- Per-skin effects

-- Classic WoW
Skins.list["Classic WoW"].effects = {
    overlay = "glossy",
    overlayColor = { r = 1, g = 0.85, b = 0.4, a = 0.20 },
    sparkColor = { r = 1, g = 0.82, b = 0.0 },
    sparkIntensity = 0.8,
    animSpeed = 0.40, animStyle = "smooth",
    accentBottom = { r = 0.65, g = 0.50, b = 0.10, a = 0.6 },
    accentTop = { r = 1.0, g = 0.85, b = 0.3, a = 0.35 },
    flashColor = { r = 1, g = 0.9, b = 0.5 },
    hoverStyle = "brighten",
    iconShape = "square", valuePosition = "right", rankStyle = "number",
    bgStyle = "gradient", bgDirection = "VERTICAL",
}

-- ElvUI
Skins.list["ElvUI"].effects = {
    overlay = "none",
    sparkColor = { r = 1, g = 1, b = 1 },
    sparkIntensity = 0.3,
    animSpeed = 0.12, animStyle = "snappy",
    flashColor = { r = 1, g = 1, b = 1 },
    hoverStyle = "borderFlash",
    iconShape = "none", valuePosition = "overlay", rankStyle = "none",
    bgStyle = "solid", bgDirection = "VERTICAL",
}

-- Glass
Skins.list["Glass"].effects = {
    overlay = "glossy",
    overlayColor = { r = 1, g = 1, b = 1, a = 0.30 },
    sparkColor = { r = 0.8, g = 0.9, b = 1.0 },
    sparkIntensity = 0.9,
    animSpeed = 0.35, animStyle = "smooth",
    accentTop = { r = 1, g = 1, b = 1, a = 0.45 },
    innerGlowTop = { r = 1, g = 1, b = 1, a = 0.25 },
    flashColor = { r = 0.8, g = 0.9, b = 1.0 },
    hoverStyle = "frost",
    iconShape = "round", valuePosition = "right", rankStyle = "number",
    bgStyle = "gradient", bgDirection = "VERTICAL",
}

-- Ember
Skins.list["Ember"].effects = {
    overlay = "bottomFade",
    overlayColor = { r = 1.0, g = 0.4, b = 0.05, a = 0.35 },
    sparkColor = { r = 1.0, g = 0.5, b = 0.1 },
    sparkIntensity = 1.0,
    animSpeed = 0.30, animStyle = "smooth",
    accentBottom = { r = 1.0, g = 0.45, b = 0.05, a = 0.8 },
    innerGlowBottom = { r = 1.0, g = 0.3, b = 0.0, a = 0.30 },
    flashColor = { r = 1.0, g = 0.6, b = 0.2 },
    hoverStyle = "ember",
    iconShape = "square", valuePosition = "right", rankStyle = "number",
    bgStyle = "dark", bgDirection = "HORIZONTAL",
}

-- Midnight
Skins.list["Midnight"].effects = {
    overlay = "innerGlow",
    overlayColor = { r = 0.5, g = 0.2, b = 0.9, a = 0.28 },
    sparkColor = { r = 0.6, g = 0.3, b = 1.0 },
    sparkIntensity = 0.8,
    animSpeed = 0.35, animStyle = "smooth",
    accentTop = { r = 0.5, g = 0.25, b = 0.85, a = 0.6 },
    innerGlowTop = { r = 0.4, g = 0.15, b = 0.7, a = 0.25 },
    innerGlowBottom = { r = 0.3, g = 0.1, b = 0.5, a = 0.15 },
    flashColor = { r = 0.7, g = 0.4, b = 1.0 },
    hoverStyle = "arcane",
    iconShape = "round", valuePosition = "right", rankStyle = "dot",
    bgStyle = "gradient", bgDirection = "VERTICAL",
}

-- Frost
Skins.list["Frost"].effects = {
    overlay = "topShine",
    overlayColor = { r = 0.7, g = 0.85, b = 1.0, a = 0.30 },
    sparkColor = { r = 0.5, g = 0.8, b = 1.0 },
    sparkIntensity = 0.9,
    animSpeed = 0.40, animStyle = "smooth",
    accentTop = { r = 0.6, g = 0.85, b = 1.0, a = 0.55 },
    accentBottom = { r = 0.3, g = 0.5, b = 0.7, a = 0.35 },
    innerGlowTop = { r = 0.6, g = 0.8, b = 1.0, a = 0.22 },
    flashColor = { r = 0.7, g = 0.9, b = 1.0 },
    hoverStyle = "frost",
    iconShape = "round", valuePosition = "right", rankStyle = "number",
    bgStyle = "gradient", bgDirection = "VERTICAL",
}

-- Toxic
Skins.list["Toxic"].effects = {
    overlay = "scanline",
    overlayColor = { r = 0, g = 0.8, b = 0.1, a = 0.18 },
    sparkColor = { r = 0.2, g = 1.0, b = 0.2 },
    sparkIntensity = 1.0,
    animSpeed = 0.18, animStyle = "snappy",
    accentLeft = { r = 0.1, g = 0.9, b = 0.1, a = 0.7 },
    accentBottom = { r = 0, g = 0.6, b = 0, a = 0.5 },
    flashColor = { r = 0.3, g = 1, b = 0.3 },
    hoverStyle = "glow",
    iconShape = "none", valuePosition = "overlay", rankStyle = "dot",
    bgStyle = "dark", bgDirection = "HORIZONTAL",
}

-- Minimal
Skins.list["Minimal"].effects = {
    overlay = "none",
    sparkColor = { r = 0.5, g = 0.5, b = 0.5 },
    sparkIntensity = 0.2,
    animSpeed = 0.25, animStyle = "smooth",
    flashColor = { r = 0.8, g = 0.8, b = 0.8 },
    hoverStyle = "subtle",
    iconShape = "none", valuePosition = "right", rankStyle = "none",
    bgStyle = "solid", bgDirection = "VERTICAL",
}

-- Royal
Skins.list["Royal"].effects = {
    overlay = "glossy",
    overlayColor = { r = 1, g = 0.85, b = 0.3, a = 0.25 },
    sparkColor = { r = 1.0, g = 0.85, b = 0.2 },
    sparkIntensity = 0.9,
    animSpeed = 0.30, animStyle = "smooth",
    accentTop = { r = 1.0, g = 0.85, b = 0.2, a = 0.6 },
    accentBottom = { r = 0.8, g = 0.65, b = 0.1, a = 0.5 },
    innerGlowTop = { r = 1.0, g = 0.9, b = 0.5, a = 0.20 },
    flashColor = { r = 1, g = 0.9, b = 0.4 },
    hoverStyle = "glow",
    iconShape = "square", valuePosition = "right", rankStyle = "number",
    bgStyle = "gradient", bgDirection = "HORIZONTAL",
}

-- Blood
Skins.list["Blood"].effects = {
    overlay = "bottomFade",
    overlayColor = { r = 0.8, g = 0.0, b = 0.0, a = 0.35 },
    sparkColor = { r = 1.0, g = 0.1, b = 0.1 },
    sparkIntensity = 1.0,
    animSpeed = 0.22, animStyle = "snappy",
    accentBottom = { r = 0.9, g = 0.05, b = 0.05, a = 0.8 },
    innerGlowBottom = { r = 0.7, g = 0.0, b = 0.0, a = 0.35 },
    flashColor = { r = 1, g = 0.2, b = 0.2 },
    hoverStyle = "ember",
    iconShape = "square", valuePosition = "right", rankStyle = "dot",
    bgStyle = "dark", bgDirection = "VERTICAL",
}

-- Ocean
Skins.list["Ocean"].effects = {
    overlay = "duoTone",
    overlayColor = { r = 0.1, g = 0.5, b = 0.6, a = 0.22 },
    overlayColor2 = { r = 0.0, g = 0.3, b = 0.5, a = 0.18 },
    sparkColor = { r = 0.2, g = 0.7, b = 0.8 },
    sparkIntensity = 0.7,
    animSpeed = 0.40, animStyle = "smooth",
    accentBottom = { r = 0.1, g = 0.6, b = 0.7, a = 0.5 },
    innerGlowBottom = { r = 0.0, g = 0.4, b = 0.6, a = 0.20 },
    flashColor = { r = 0.3, g = 0.8, b = 0.9 },
    hoverStyle = "frost",
    iconShape = "round", valuePosition = "right", rankStyle = "number",
    bgStyle = "gradient", bgDirection = "HORIZONTAL",
}

-- Arcane
Skins.list["Arcane"].effects = {
    overlay = "innerGlow",
    overlayColor = { r = 0.7, g = 0.2, b = 1.0, a = 0.30 },
    sparkColor = { r = 0.8, g = 0.3, b = 1.0 },
    sparkIntensity = 1.0,
    animSpeed = 0.28, animStyle = "elastic",
    accentTop = { r = 0.7, g = 0.2, b = 1.0, a = 0.6 },
    innerGlowTop = { r = 0.6, g = 0.15, b = 0.9, a = 0.30 },
    innerGlowBottom = { r = 0.4, g = 0.1, b = 0.7, a = 0.18 },
    flashColor = { r = 0.9, g = 0.5, b = 1.0 },
    hoverStyle = "arcane",
    iconShape = "round", valuePosition = "right", rankStyle = "dot",
    bgStyle = "gradient", bgDirection = "VERTICAL",
}

-- Shadow
Skins.list["Shadow"].effects = {
    overlay = "none",
    sparkColor = { r = 0.3, g = 0.3, b = 0.35 },
    sparkIntensity = 0.15,
    animSpeed = 0.15, animStyle = "snappy",
    accentBottom = { r = 0.2, g = 0.2, b = 0.25, a = 0.2 },
    flashColor = { r = 0.4, g = 0.4, b = 0.5 },
    hoverStyle = "subtle",
    iconShape = "none", valuePosition = "overlay", rankStyle = "none",
    bgStyle = "solid", bgDirection = "VERTICAL",
}

-- Nature
Skins.list["Nature"].effects = {
    overlay = "topShine",
    overlayColor = { r = 0.4, g = 0.7, b = 0.2, a = 0.22 },
    sparkColor = { r = 0.5, g = 0.8, b = 0.2 },
    sparkIntensity = 0.7,
    animSpeed = 0.38, animStyle = "smooth",
    accentBottom = { r = 0.35, g = 0.55, b = 0.15, a = 0.5 },
    innerGlowTop = { r = 0.3, g = 0.5, b = 0.1, a = 0.18 },
    flashColor = { r = 0.6, g = 0.9, b = 0.3 },
    hoverStyle = "glow",
    iconShape = "square", valuePosition = "right", rankStyle = "number",
    bgStyle = "gradient", bgDirection = "VERTICAL",
}

-- Light
Skins.list["Light"].effects = {
    overlay = "topShine",
    overlayColor = { r = 1, g = 1, b = 1, a = 0.35 },
    sparkColor = { r = 0.4, g = 0.5, b = 0.7 },
    sparkIntensity = 0.5,
    animSpeed = 0.30, animStyle = "smooth",
    accentTop = { r = 1, g = 1, b = 1, a = 0.4 },
    flashColor = { r = 1, g = 1, b = 1 },
    hoverStyle = "brighten",
    iconShape = "square", valuePosition = "right", rankStyle = "number",
    bgStyle = "solid", bgDirection = "VERTICAL",
}

-- Copper
Skins.list["Copper"].effects = {
    overlay = "glossy",
    overlayColor = { r = 1, g = 0.7, b = 0.3, a = 0.22 },
    sparkColor = { r = 0.9, g = 0.6, b = 0.2 },
    sparkIntensity = 0.8,
    animSpeed = 0.32, animStyle = "smooth",
    accentTop = { r = 0.85, g = 0.60, b = 0.25, a = 0.5 },
    accentBottom = { r = 0.6, g = 0.40, b = 0.15, a = 0.55 },
    innerGlowTop = { r = 0.9, g = 0.7, b = 0.4, a = 0.18 },
    flashColor = { r = 1, g = 0.75, b = 0.35 },
    hoverStyle = "glow",
    iconShape = "square", valuePosition = "right", rankStyle = "number",
    bgStyle = "gradient", bgDirection = "HORIZONTAL",
}

-- Holo
Skins.list["Holo"].effects = {
    overlay = "holographic",
    overlayColor = { r = 0.5, g = 0.7, b = 1.0, a = 0.22 },
    overlayColor2 = { r = 1.0, g = 0.5, b = 0.7, a = 0.18 },
    sparkColor = { r = 0.8, g = 0.8, b = 1.0 },
    sparkIntensity = 0.8,
    animSpeed = 0.30, animStyle = "elastic",
    accentTop = { r = 0.6, g = 0.8, b = 1.0, a = 0.5 },
    accentBottom = { r = 1.0, g = 0.6, b = 0.8, a = 0.4 },
    flashColor = { r = 1, g = 1, b = 1 },
    hoverStyle = "holoPulse",
    iconShape = "round", valuePosition = "right", rankStyle = "dot",
    bgStyle = "gradient", bgDirection = "HORIZONTAL",
}

-- Warcraft
Skins.list["Warcraft"].effects = {
    overlay = "glossy",
    overlayColor = { r = 1, g = 0.8, b = 0.2, a = 0.22 },
    sparkColor = { r = 1, g = 0.85, b = 0.3 },
    sparkIntensity = 0.9,
    animSpeed = 0.35, animStyle = "smooth",
    accentTop = { r = 0.8, g = 0.65, b = 0.15, a = 0.5 },
    accentBottom = { r = 0.6, g = 0.45, b = 0.10, a = 0.55 },
    flashColor = { r = 1, g = 0.9, b = 0.5 },
    hoverStyle = "brighten",
    iconShape = "square", valuePosition = "right", rankStyle = "number",
    bgStyle = "gradient", bgDirection = "VERTICAL",
}

-- Pink
Skins.list["Pink"].effects = {
    overlay = "glossy",
    overlayColor = { r = 1.0, g = 0.6, b = 0.8, a = 0.28 },
    sparkColor = { r = 1.0, g = 0.5, b = 0.7 },
    sparkIntensity = 0.8,
    animSpeed = 0.28, animStyle = "elastic",
    accentTop = { r = 1.0, g = 0.6, b = 0.8, a = 0.5 },
    accentBottom = { r = 0.9, g = 0.4, b = 0.65, a = 0.4 },
    innerGlowTop = { r = 1.0, g = 0.7, b = 0.85, a = 0.22 },
    flashColor = { r = 1, g = 0.7, b = 0.85 },
    hoverStyle = "glow",
    iconShape = "round", valuePosition = "right", rankStyle = "dot",
    bgStyle = "gradient", bgDirection = "VERTICAL",
}

-- Edge Display
Skins.list["Edge Display"].effects = {
    overlay = "none",
    sparkColor = { r = 1, g = 1, b = 1 },
    sparkIntensity = 0.4,
    animSpeed = 0.18, animStyle = "snappy",
    flashColor = { r = 1, g = 1, b = 1 },
    hoverStyle = "borderFlash",
    iconShape = "square", valuePosition = "overlay", rankStyle = "number",
    bgStyle = "dark", bgDirection = "VERTICAL",
}

-- Cyberpunk
Skins.list["Cyberpunk"].effects = {
    overlay = "innerGlow",
    overlayColor = { r = 1.0, g = 0.0, b = 0.5, a = 0.30 },
    sparkColor = { r = 1.0, g = 0.0, b = 0.6 },
    sparkIntensity = 1.0,
    animSpeed = 0.18, animStyle = "snappy",
    accentTop = { r = 1.0, g = 0.0, b = 0.55, a = 0.7 },
    accentBottom = { r = 0.8, g = 0.0, b = 0.4, a = 0.55 },
    innerGlowTop = { r = 1.0, g = 0.0, b = 0.5, a = 0.30 },
    innerGlowBottom = { r = 0.8, g = 0.0, b = 0.4, a = 0.20 },
    flashColor = { r = 1, g = 0, b = 0.6 },
    hoverStyle = "neonPulse",
    iconShape = "round", valuePosition = "overlay", rankStyle = "dot",
    bgStyle = "dark", bgDirection = "HORIZONTAL",
}

-- =============================================================================
-- v2.4.9 Theme Pack — 3 new skins filling stylistic gaps
-- =============================================================================

-- Terminal: retro CRT hacker aesthetic, monospace green on near-black,
-- subtle scanline overlay, sharp angular edges. For people who miss DOS.
Skins.list["Terminal"] = {
    name = "Terminal",
    description = "Retro CRT terminal — phosphor green on black, scanlines",
    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.01, g = 0.03, b = 0.01, a = 0.96 },
        border = "Interface\\Buttons\\WHITE8X8",
        borderColor = { r = 0.18, g = 0.55, b = 0.22, a = 1 },
        borderSize = 1, borderStyle = "thin", inset = 1, cornerRadius = 0,
    },
    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.02, g = 0.06, b = 0.02, a = 1 },
        height = 20,
        font = "Fonts\\ARIALN.TTF", fontSize = 11, fontFlags = "OUTLINE, MONOCHROME",
        fontColor = { r = 0.55, g = 1.00, b = 0.55, a = 1 },
        style = "accent",
        accentColor = { r = 0.20, g = 0.95, b = 0.30, a = 1 }, accentHeight = 1,
        gradientStart = { r = 0.02, g = 0.06, b = 0.02, a = 1 },
        gradientEnd   = { r = 0.01, g = 0.03, b = 0.01, a = 1 },
    },
    bar = {
        texture = "EDM Flat", fallbackTexture = "Interface\\Buttons\\WHITE8X8",
        height = 14, spacing = 1,
        backgroundColor = { r = 0.03, g = 0.08, b = 0.03, a = 0.85 },
        font = "Fonts\\ARIALN.TTF", fontSize = 10, fontFlags = "OUTLINE, MONOCHROME",
        fontColor = { r = 0.70, g = 1.00, b = 0.65, a = 1 },
        rankFont = "Fonts\\ARIALN.TTF", rankFontSize = 9, iconSize = 12, padding = 2,
        showShadow = true,
        shadowColor = { r = 0.10, g = 0.80, b = 0.20, a = 0.5 }, shadowOffset = 1,
        glowOnHover = true,
        glowColor = { r = 0.20, g = 1.00, b = 0.30, a = 0.20 },
        barStyle = "flat", borderStyle = "thin",
        borderColor = { r = 0.20, g = 0.55, b = 0.25, a = 0.5 },
        iconStyle = "square", valuePosition = "right",
        textShadow = true, classColorBg = false,
    },
    effects = {
        overlay = "scanlines",
        overlayColor = { r = 0.10, g = 1.00, b = 0.25, a = 0.08 },
        sparkColor = { r = 0.20, g = 1.00, b = 0.30 }, sparkIntensity = 0.6,
        animSpeed = 0.10, animStyle = "stepped",
        accentBottom = { r = 0.20, g = 0.95, b = 0.30, a = 0.6 },
        flashColor = { r = 0.5, g = 1.0, b = 0.5 },
        hoverStyle = "highlight",
        iconShape = "square", valuePosition = "right", rankStyle = "bracket",
        bgStyle = "solid", bgDirection = "VERTICAL",
    },
    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.01, g = 0.04, b = 0.01, a = 0.98 },
        borderColor = { r = 0.20, g = 0.95, b = 0.30, a = 1 },
        headerFont = "Fonts\\ARIALN.TTF", headerFontSize = 12,
        headerFontFlags = "OUTLINE, MONOCHROME",
        font = "Fonts\\ARIALN.TTF", fontSize = 10, fontFlags = "MONOCHROME",
        padding = 8,
    },
    scrollbar = {
        width = 4,
        backgroundColor = { r = 0.02, g = 0.06, b = 0.02, a = 0.85 },
        thumbColor = { r = 0.20, g = 0.55, b = 0.25, a = 0.9 },
        thumbHoverColor = { r = 0.30, g = 0.95, b = 0.35, a = 1 },
    },
    button = {
        backgroundColor = { r = 0.03, g = 0.08, b = 0.03, a = 1 },
        hoverColor = { r = 0.08, g = 0.20, b = 0.10, a = 1 },
        pressedColor = { r = 0.01, g = 0.04, b = 0.01, a = 1 },
        font = "Fonts\\ARIALN.TTF", fontSize = 10, fontFlags = "MONOCHROME",
    },
    graph = {
        backgroundColor = { r = 0.01, g = 0.03, b = 0.01, a = 0.95 },
        gridColor = { r = 0.15, g = 0.40, b = 0.18, a = 0.30 },
        lineWidth = 1,
        damageColor = { r = 0.95, g = 0.50, b = 0.30, a = 1 },
        healingColor = { r = 0.30, g = 1.00, b = 0.45, a = 1 },
        legendFont = "Fonts\\ARIALN.TTF", legendFontSize = 9,
    },
}

-- Sakura: soft rose pastel, gentle gradients, calm and pleasant.
-- The opposite of the dark themes — for daytime / lighter UI moods.
Skins.list["Sakura"] = {
    name = "Sakura",
    description = "Soft rose pastel — gentle gradients, cherry blossom palette",
    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.16, g = 0.08, b = 0.13, a = 0.92 },
        border = "Interface\\Buttons\\WHITE8X8",
        borderColor = { r = 0.85, g = 0.55, b = 0.70, a = 0.75 },
        borderSize = 1, borderStyle = "thin", inset = 2, cornerRadius = 4,
    },
    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.22, g = 0.11, b = 0.17, a = 1 },
        height = 24,
        font = "Fonts\\FRIZQT__.TTF", fontSize = 12, fontFlags = "OUTLINE",
        fontColor = { r = 1.00, g = 0.86, b = 0.92, a = 1 },
        style = "gradient",
        accentColor = { r = 1.00, g = 0.55, b = 0.75, a = 1 }, accentHeight = 2,
        gradientStart = { r = 0.30, g = 0.13, b = 0.22, a = 1 },
        gradientEnd   = { r = 0.18, g = 0.09, b = 0.14, a = 1 },
    },
    bar = {
        texture = "EDM Velvet", fallbackTexture = "Interface\\TargetingFrame\\UI-StatusBar",
        height = 18, spacing = 2,
        backgroundColor = { r = 0.18, g = 0.10, b = 0.15, a = 0.65 },
        font = "Fonts\\FRIZQT__.TTF", fontSize = 11, fontFlags = "OUTLINE",
        fontColor = { r = 1.00, g = 0.92, b = 0.95, a = 1 },
        rankFont = "Fonts\\FRIZQT__.TTF", rankFontSize = 10, iconSize = 16, padding = 3,
        showShadow = true,
        shadowColor = { r = 0.40, g = 0.10, b = 0.20, a = 0.5 }, shadowOffset = 1,
        glowOnHover = true,
        glowColor = { r = 1.00, g = 0.55, b = 0.75, a = 0.25 },
        barStyle = "gradient", borderStyle = "soft",
        borderColor = { r = 0.85, g = 0.55, b = 0.70, a = 0.4 },
        iconStyle = "rounded", valuePosition = "right",
        textShadow = true, classColorBg = false,
    },
    effects = {
        overlay = "petals",
        overlayColor = { r = 1.00, g = 0.75, b = 0.85, a = 0.15 },
        sparkColor = { r = 1.00, g = 0.65, b = 0.80 }, sparkIntensity = 0.7,
        animSpeed = 0.45, animStyle = "smooth",
        accentTop = { r = 1.00, g = 0.75, b = 0.85, a = 0.45 },
        accentBottom = { r = 0.85, g = 0.40, b = 0.60, a = 0.55 },
        flashColor = { r = 1, g = 0.7, b = 0.85 },
        hoverStyle = "softGlow",
        iconShape = "rounded", valuePosition = "right", rankStyle = "number",
        bgStyle = "gradient", bgDirection = "VERTICAL",
    },
    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.20, g = 0.10, b = 0.15, a = 0.96 },
        borderColor = { r = 0.85, g = 0.55, b = 0.70, a = 1 },
        headerFont = "Fonts\\FRIZQT__.TTF", headerFontSize = 13, headerFontFlags = "OUTLINE",
        font = "Fonts\\FRIZQT__.TTF", fontSize = 11, fontFlags = "",
        padding = 10,
    },
    scrollbar = {
        width = 6,
        backgroundColor = { r = 0.18, g = 0.10, b = 0.15, a = 0.7 },
        thumbColor = { r = 0.55, g = 0.30, b = 0.42, a = 0.9 },
        thumbHoverColor = { r = 1.00, g = 0.55, b = 0.75, a = 1 },
    },
    button = {
        backgroundColor = { r = 0.25, g = 0.13, b = 0.19, a = 1 },
        hoverColor = { r = 0.45, g = 0.22, b = 0.34, a = 1 },
        pressedColor = { r = 0.18, g = 0.09, b = 0.13, a = 1 },
        font = "Fonts\\FRIZQT__.TTF", fontSize = 10, fontFlags = "",
    },
    graph = {
        backgroundColor = { r = 0.13, g = 0.06, b = 0.10, a = 0.95 },
        gridColor = { r = 0.55, g = 0.30, b = 0.42, a = 0.35 },
        lineWidth = 2,
        damageColor = { r = 1.00, g = 0.45, b = 0.60, a = 1 },
        healingColor = { r = 0.65, g = 1.00, b = 0.80, a = 1 },
        legendFont = "Fonts\\FRIZQT__.TTF", legendFontSize = 10,
    },
}

-- Bloodforge: Death Knight aesthetic — deep crimson on iron-gray,
-- runic accents, heavy serif font, gothic feel.
Skins.list["Bloodforge"] = {
    name = "Bloodforge",
    description = "Death Knight runic — crimson on iron, gothic serif",
    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.08, g = 0.05, b = 0.05, a = 0.95 },
        border = "Interface\\Buttons\\WHITE8X8",
        borderColor = { r = 0.55, g = 0.08, b = 0.10, a = 1 },
        borderSize = 2, borderStyle = "double", inset = 2, cornerRadius = 0,
    },
    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.12, g = 0.05, b = 0.06, a = 1 },
        height = 26,
        font = "Fonts\\MORPHEUS.TTF", fontSize = 13, fontFlags = "OUTLINE",
        fontColor = { r = 0.95, g = 0.85, b = 0.85, a = 1 },
        style = "gradient",
        accentColor = { r = 0.75, g = 0.10, b = 0.12, a = 1 }, accentHeight = 2,
        gradientStart = { r = 0.20, g = 0.05, b = 0.06, a = 1 },
        gradientEnd   = { r = 0.08, g = 0.02, b = 0.03, a = 1 },
    },
    bar = {
        texture = "EDM Ember", fallbackTexture = "Interface\\TargetingFrame\\UI-StatusBar",
        height = 20, spacing = 2,
        backgroundColor = { r = 0.10, g = 0.04, b = 0.05, a = 0.80 },
        font = "Fonts\\MORPHEUS.TTF", fontSize = 12, fontFlags = "OUTLINE",
        fontColor = { r = 0.98, g = 0.88, b = 0.85, a = 1 },
        rankFont = "Fonts\\MORPHEUS.TTF", rankFontSize = 11, iconSize = 18, padding = 3,
        showShadow = true,
        shadowColor = { r = 0.50, g = 0.0, b = 0.0, a = 0.65 }, shadowOffset = 2,
        glowOnHover = true,
        glowColor = { r = 0.90, g = 0.10, b = 0.15, a = 0.35 },
        barStyle = "gradient", borderStyle = "rune",
        borderColor = { r = 0.55, g = 0.10, b = 0.12, a = 0.65 },
        iconStyle = "square", valuePosition = "right",
        textShadow = true, classColorBg = false,
    },
    effects = {
        overlay = "runeGlow",
        overlayColor = { r = 0.90, g = 0.05, b = 0.10, a = 0.22 },
        sparkColor = { r = 1.00, g = 0.15, b = 0.20 }, sparkIntensity = 0.95,
        animSpeed = 0.22, animStyle = "snappy",
        accentTop = { r = 0.95, g = 0.15, b = 0.20, a = 0.55 },
        accentBottom = { r = 0.55, g = 0.05, b = 0.08, a = 0.70 },
        innerGlowTop = { r = 0.85, g = 0.05, b = 0.10, a = 0.25 },
        innerGlowBottom = { r = 0.45, g = 0.05, b = 0.08, a = 0.15 },
        flashColor = { r = 1, g = 0.1, b = 0.15 },
        hoverStyle = "bloodPulse",
        iconShape = "square", valuePosition = "right", rankStyle = "rune",
        bgStyle = "darkGradient", bgDirection = "VERTICAL",
    },
    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.08, g = 0.03, b = 0.04, a = 0.98 },
        borderColor = { r = 0.65, g = 0.10, b = 0.12, a = 1 },
        headerFont = "Fonts\\MORPHEUS.TTF", headerFontSize = 14, headerFontFlags = "OUTLINE",
        font = "Fonts\\MORPHEUS.TTF", fontSize = 11, fontFlags = "",
        padding = 10,
    },
    scrollbar = {
        width = 7,
        backgroundColor = { r = 0.10, g = 0.04, b = 0.05, a = 0.85 },
        thumbColor = { r = 0.45, g = 0.08, b = 0.10, a = 0.95 },
        thumbHoverColor = { r = 0.95, g = 0.15, b = 0.20, a = 1 },
    },
    button = {
        backgroundColor = { r = 0.15, g = 0.06, b = 0.07, a = 1 },
        hoverColor = { r = 0.40, g = 0.08, b = 0.10, a = 1 },
        pressedColor = { r = 0.08, g = 0.03, b = 0.04, a = 1 },
        font = "Fonts\\MORPHEUS.TTF", fontSize = 11, fontFlags = "OUTLINE",
    },
    graph = {
        backgroundColor = { r = 0.06, g = 0.02, b = 0.03, a = 0.96 },
        gridColor = { r = 0.40, g = 0.08, b = 0.10, a = 0.35 },
        lineWidth = 2,
        damageColor = { r = 1.00, g = 0.20, b = 0.25, a = 1 },
        healingColor = { r = 0.50, g = 0.85, b = 0.40, a = 1 },
        legendFont = "Fonts\\MORPHEUS.TTF", legendFontSize = 10,
    },
}

-- Vaporwave: 80s Y2K aesthetic — magenta/cyan/violet, dreamy gradients,
-- Skyline grid texture, neon-with-soft-edges. NOT Cyberpunk (that's harsher);
-- this is the Lisa Frank / Macintosh Plus / sunset-grid mood.
Skins.list["Vaporwave"] = {
    name = "Vaporwave",
    description = "Y2K sunset — magenta, cyan and violet on twilight grid",
    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.10, g = 0.05, b = 0.22, a = 0.94 },
        border = "Interface\\Buttons\\WHITE8X8",
        borderColor = { r = 1.00, g = 0.40, b = 0.85, a = 0.85 },
        borderSize = 2, borderStyle = "glow", inset = 2, cornerRadius = 0,
    },
    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.14, g = 0.07, b = 0.28, a = 1 },
        height = 26,
        font = "Fonts\\FRIZQT__.TTF", fontSize = 13, fontFlags = "OUTLINE",
        fontColor = { r = 0.40, g = 1.00, b = 0.95, a = 1 },
        style = "gradient",
        accentColor = { r = 1.00, g = 0.30, b = 0.85, a = 1 }, accentHeight = 3,
        gradientStart = { r = 0.40, g = 0.10, b = 0.55, a = 1 },
        gradientEnd   = { r = 0.10, g = 0.05, b = 0.22, a = 1 },
    },
    bar = {
        texture = "EDM Skyline", fallbackTexture = "Interface\\TargetingFrame\\UI-StatusBar",
        height = 20, spacing = 2,
        backgroundColor = { r = 0.12, g = 0.06, b = 0.24, a = 0.70 },
        font = "Fonts\\FRIZQT__.TTF", fontSize = 12, fontFlags = "OUTLINE",
        fontColor = { r = 0.95, g = 0.95, b = 1.00, a = 1 },
        rankFont = "Fonts\\FRIZQT__.TTF", rankFontSize = 10, iconSize = 18, padding = 3,
        showShadow = true,
        shadowColor = { r = 1.00, g = 0.20, b = 0.85, a = 0.55 }, shadowOffset = 2,
        glowOnHover = true,
        glowColor = { r = 0.40, g = 1.00, b = 0.95, a = 0.30 },
        barStyle = "gradient", borderStyle = "neonOutline",
        borderColor = { r = 1.00, g = 0.40, b = 0.85, a = 0.55 },
        iconStyle = "rounded", valuePosition = "right",
        textShadow = true, classColorBg = false,
    },
    effects = {
        overlay = "horizonGlow",
        overlayColor = { r = 1.00, g = 0.55, b = 0.85, a = 0.25 },
        sparkColor = { r = 0.40, g = 1.00, b = 0.95 }, sparkIntensity = 0.9,
        animSpeed = 0.32, animStyle = "smooth",
        accentTop = { r = 1.00, g = 0.45, b = 0.85, a = 0.65 },
        accentBottom = { r = 0.30, g = 0.85, b = 1.00, a = 0.55 },
        innerGlowTop = { r = 1.00, g = 0.40, b = 0.85, a = 0.25 },
        innerGlowBottom = { r = 0.40, g = 1.00, b = 0.95, a = 0.20 },
        flashColor = { r = 1, g = 0.5, b = 0.95 },
        hoverStyle = "softPulse",
        iconShape = "rounded", valuePosition = "right", rankStyle = "number",
        bgStyle = "gradient", bgDirection = "VERTICAL",
    },
    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.10, g = 0.05, b = 0.22, a = 0.97 },
        borderColor = { r = 1.00, g = 0.40, b = 0.85, a = 1 },
        headerFont = "Fonts\\FRIZQT__.TTF", headerFontSize = 13, headerFontFlags = "OUTLINE",
        font = "Fonts\\FRIZQT__.TTF", fontSize = 11, fontFlags = "",
        padding = 10,
    },
    scrollbar = {
        width = 6,
        backgroundColor = { r = 0.14, g = 0.07, b = 0.28, a = 0.75 },
        thumbColor = { r = 0.60, g = 0.20, b = 0.65, a = 0.9 },
        thumbHoverColor = { r = 1.00, g = 0.40, b = 0.85, a = 1 },
    },
    button = {
        backgroundColor = { r = 0.18, g = 0.08, b = 0.30, a = 1 },
        hoverColor = { r = 0.40, g = 0.15, b = 0.55, a = 1 },
        pressedColor = { r = 0.10, g = 0.05, b = 0.20, a = 1 },
        font = "Fonts\\FRIZQT__.TTF", fontSize = 11, fontFlags = "",
    },
    graph = {
        backgroundColor = { r = 0.08, g = 0.04, b = 0.18, a = 0.96 },
        gridColor = { r = 0.70, g = 0.25, b = 0.60, a = 0.30 },
        lineWidth = 2,
        damageColor = { r = 1.00, g = 0.40, b = 0.85, a = 1 },
        healingColor = { r = 0.40, g = 1.00, b = 0.95, a = 1 },
        legendFont = "Fonts\\FRIZQT__.TTF", legendFontSize = 10,
    },
}

-- Newsprint: anti-color skin. Cream paper, black ink, serif. Class colors
-- are intentionally muted so the typography does the talking. For people who
-- find the rainbow of class colors visually noisy.
Skins.list["Newsprint"] = {
    name = "Newsprint",
    description = "Cream paper, black ink, serif — minimum color, maximum legibility",
    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.94, g = 0.91, b = 0.84, a = 0.98 },
        border = "Interface\\Buttons\\WHITE8X8",
        borderColor = { r = 0.15, g = 0.13, b = 0.10, a = 1 },
        borderSize = 2, borderStyle = "thin", inset = 2, cornerRadius = 0,
    },
    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.12, g = 0.10, b = 0.08, a = 1 },
        height = 24,
        font = "Fonts\\MORPHEUS.TTF", fontSize = 14, fontFlags = "",
        fontColor = { r = 0.97, g = 0.94, b = 0.87, a = 1 },
        style = "solid",
        accentColor = { r = 0.50, g = 0.30, b = 0.10, a = 1 }, accentHeight = 1,
        gradientStart = { r = 0.12, g = 0.10, b = 0.08, a = 1 },
        gradientEnd   = { r = 0.12, g = 0.10, b = 0.08, a = 1 },
    },
    bar = {
        texture = "EDM Flat", fallbackTexture = "Interface\\Buttons\\WHITE8X8",
        height = 18, spacing = 1,
        backgroundColor = { r = 0.90, g = 0.86, b = 0.78, a = 0.85 },
        font = "Fonts\\MORPHEUS.TTF", fontSize = 12, fontFlags = "",
        fontColor = { r = 0.08, g = 0.07, b = 0.05, a = 1 },
        rankFont = "Fonts\\MORPHEUS.TTF", rankFontSize = 11, iconSize = 14, padding = 3,
        showShadow = false,
        shadowColor = { r = 0, g = 0, b = 0, a = 0 }, shadowOffset = 0,
        glowOnHover = true,
        glowColor = { r = 0.20, g = 0.15, b = 0.10, a = 0.12 },
        barStyle = "flat", borderStyle = "thin",
        borderColor = { r = 0.30, g = 0.25, b = 0.18, a = 0.55 },
        iconStyle = "square", valuePosition = "right",
        textShadow = false, classColorBg = false,
    },
    effects = {
        overlay = "paperGrain",
        overlayColor = { r = 0.30, g = 0.20, b = 0.10, a = 0.05 },
        sparkColor = { r = 0.20, g = 0.15, b = 0.10 }, sparkIntensity = 0.3,
        animSpeed = 0.45, animStyle = "smooth",
        accentBottom = { r = 0.30, g = 0.20, b = 0.10, a = 0.55 },
        flashColor = { r = 0.6, g = 0.5, b = 0.3 },
        hoverStyle = "subtleHighlight",
        iconShape = "square", valuePosition = "right", rankStyle = "roman",
        bgStyle = "solid", bgDirection = "HORIZONTAL",
    },
    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.96, g = 0.93, b = 0.86, a = 0.99 },
        borderColor = { r = 0.15, g = 0.13, b = 0.10, a = 1 },
        headerFont = "Fonts\\MORPHEUS.TTF", headerFontSize = 14, headerFontFlags = "",
        font = "Fonts\\MORPHEUS.TTF", fontSize = 11, fontFlags = "",
        padding = 10,
    },
    scrollbar = {
        width = 8,
        backgroundColor = { r = 0.85, g = 0.80, b = 0.72, a = 0.85 },
        thumbColor = { r = 0.35, g = 0.28, b = 0.20, a = 0.95 },
        thumbHoverColor = { r = 0.12, g = 0.10, b = 0.08, a = 1 },
    },
    button = {
        backgroundColor = { r = 0.85, g = 0.80, b = 0.70, a = 1 },
        hoverColor = { r = 0.78, g = 0.70, b = 0.58, a = 1 },
        pressedColor = { r = 0.70, g = 0.60, b = 0.48, a = 1 },
        font = "Fonts\\MORPHEUS.TTF", fontSize = 11, fontFlags = "",
    },
    graph = {
        backgroundColor = { r = 0.92, g = 0.88, b = 0.80, a = 0.97 },
        gridColor = { r = 0.30, g = 0.25, b = 0.18, a = 0.25 },
        lineWidth = 2,
        damageColor = { r = 0.55, g = 0.10, b = 0.05, a = 1 },
        healingColor = { r = 0.10, g = 0.35, b = 0.15, a = 1 },
        legendFont = "Fonts\\MORPHEUS.TTF", legendFontSize = 10,
    },
}

-- Tactical: military HUD aesthetic — amber on dark olive, monospace,
-- crosshair-style accents. Reads like the displays in a cockpit.
Skins.list["Tactical"] = {
    name = "Tactical",
    description = "Military HUD — amber on dark olive, monospace, crosshair accents",
    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.04, g = 0.07, b = 0.04, a = 0.95 },
        border = "Interface\\Buttons\\WHITE8X8",
        borderColor = { r = 0.85, g = 0.55, b = 0.10, a = 0.95 },
        borderSize = 1, borderStyle = "thin", inset = 1, cornerRadius = 0,
    },
    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.06, g = 0.09, b = 0.05, a = 1 },
        height = 22,
        font = "Fonts\\ARIALN.TTF", fontSize = 12, fontFlags = "OUTLINE, MONOCHROME",
        fontColor = { r = 1.00, g = 0.75, b = 0.20, a = 1 },
        style = "accent",
        accentColor = { r = 1.00, g = 0.60, b = 0.10, a = 1 }, accentHeight = 1,
        gradientStart = { r = 0.06, g = 0.09, b = 0.05, a = 1 },
        gradientEnd   = { r = 0.04, g = 0.07, b = 0.04, a = 1 },
    },
    bar = {
        texture = "EDM Matte", fallbackTexture = "Interface\\Buttons\\WHITE8X8",
        height = 16, spacing = 1,
        backgroundColor = { r = 0.05, g = 0.08, b = 0.04, a = 0.88 },
        font = "Fonts\\ARIALN.TTF", fontSize = 11, fontFlags = "OUTLINE, MONOCHROME",
        fontColor = { r = 0.95, g = 0.80, b = 0.35, a = 1 },
        rankFont = "Fonts\\ARIALN.TTF", rankFontSize = 9, iconSize = 14, padding = 2,
        showShadow = true,
        shadowColor = { r = 0.30, g = 0.20, b = 0.05, a = 0.6 }, shadowOffset = 1,
        glowOnHover = true,
        glowColor = { r = 1.00, g = 0.60, b = 0.10, a = 0.22 },
        barStyle = "flat", borderStyle = "tactical",
        borderColor = { r = 0.55, g = 0.35, b = 0.08, a = 0.7 },
        iconStyle = "square", valuePosition = "right",
        textShadow = true, classColorBg = false,
    },
    effects = {
        overlay = "scanlines",
        overlayColor = { r = 1.00, g = 0.55, b = 0.10, a = 0.10 },
        sparkColor = { r = 1.00, g = 0.70, b = 0.15 }, sparkIntensity = 0.7,
        animSpeed = 0.15, animStyle = "stepped",
        accentTop = { r = 1.00, g = 0.65, b = 0.15, a = 0.50 },
        accentBottom = { r = 0.50, g = 0.30, b = 0.08, a = 0.70 },
        flashColor = { r = 1, g = 0.7, b = 0.2 },
        hoverStyle = "highlight",
        iconShape = "square", valuePosition = "right", rankStyle = "bracket",
        bgStyle = "solid", bgDirection = "VERTICAL",
    },
    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.04, g = 0.07, b = 0.04, a = 0.98 },
        borderColor = { r = 1.00, g = 0.60, b = 0.10, a = 1 },
        headerFont = "Fonts\\ARIALN.TTF", headerFontSize = 12,
        headerFontFlags = "OUTLINE, MONOCHROME",
        font = "Fonts\\ARIALN.TTF", fontSize = 10, fontFlags = "MONOCHROME",
        padding = 8,
    },
    scrollbar = {
        width = 5,
        backgroundColor = { r = 0.06, g = 0.09, b = 0.05, a = 0.85 },
        thumbColor = { r = 0.45, g = 0.30, b = 0.08, a = 0.9 },
        thumbHoverColor = { r = 1.00, g = 0.65, b = 0.15, a = 1 },
    },
    button = {
        backgroundColor = { r = 0.08, g = 0.11, b = 0.06, a = 1 },
        hoverColor = { r = 0.20, g = 0.18, b = 0.08, a = 1 },
        pressedColor = { r = 0.04, g = 0.07, b = 0.04, a = 1 },
        font = "Fonts\\ARIALN.TTF", fontSize = 10, fontFlags = "MONOCHROME",
    },
    graph = {
        backgroundColor = { r = 0.03, g = 0.05, b = 0.03, a = 0.97 },
        gridColor = { r = 0.50, g = 0.35, b = 0.08, a = 0.30 },
        lineWidth = 1,
        damageColor = { r = 1.00, g = 0.55, b = 0.10, a = 1 },
        healingColor = { r = 0.30, g = 1.00, b = 0.40, a = 1 },
        legendFont = "Fonts\\ARIALN.TTF", legendFontSize = 9,
    },
}

-- Brutalist: architecture-inspired heavy minimalism. Raw concrete grays,
-- oversized typography, fat black borders. Nothing soft, nothing decorated.
Skins.list["Brutalist"] = {
    name = "Brutalist",
    description = "Raw concrete and heavy typography — architectural minimalism",
    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.18, g = 0.18, b = 0.18, a = 1.0 },
        border = "Interface\\Buttons\\WHITE8X8",
        borderColor = { r = 0.00, g = 0.00, b = 0.00, a = 1 },
        borderSize = 3, borderStyle = "thin", inset = 3, cornerRadius = 0,
    },
    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.00, g = 0.00, b = 0.00, a = 1 },
        height = 30,
        font = "Fonts\\FRIZQT__.TTF", fontSize = 16, fontFlags = "",
        fontColor = { r = 1.00, g = 1.00, b = 1.00, a = 1 },
        style = "solid",
        accentColor = { r = 1.00, g = 0.95, b = 0.10, a = 1 }, accentHeight = 0,
        gradientStart = { r = 0.00, g = 0.00, b = 0.00, a = 1 },
        gradientEnd   = { r = 0.00, g = 0.00, b = 0.00, a = 1 },
    },
    bar = {
        texture = "EDM Flat", fallbackTexture = "Interface\\Buttons\\WHITE8X8",
        height = 24, spacing = 3,
        backgroundColor = { r = 0.28, g = 0.28, b = 0.28, a = 1 },
        font = "Fonts\\FRIZQT__.TTF", fontSize = 14, fontFlags = "",
        fontColor = { r = 1.00, g = 1.00, b = 1.00, a = 1 },
        rankFont = "Fonts\\FRIZQT__.TTF", rankFontSize = 14, iconSize = 20, padding = 4,
        showShadow = false,
        shadowColor = { r = 0, g = 0, b = 0, a = 0 }, shadowOffset = 0,
        glowOnHover = false,
        glowColor = { r = 1.00, g = 0.95, b = 0.10, a = 0.5 },
        barStyle = "flat", borderStyle = "heavy",
        borderColor = { r = 0.00, g = 0.00, b = 0.00, a = 1 },
        iconStyle = "square", valuePosition = "right",
        textShadow = false, classColorBg = true,
    },
    effects = {
        overlay = "none",
        overlayColor = { r = 0, g = 0, b = 0, a = 0 },
        sparkColor = { r = 1, g = 0.95, b = 0.10 }, sparkIntensity = 0.0,
        animSpeed = 0.05, animStyle = "stepped",
        accentTop = { r = 1, g = 0.95, b = 0.10, a = 1 },
        accentBottom = { r = 0, g = 0, b = 0, a = 1 },
        flashColor = { r = 1, g = 0.95, b = 0.10 },
        hoverStyle = "blockInvert",
        iconShape = "square", valuePosition = "right", rankStyle = "bold",
        bgStyle = "solid", bgDirection = "HORIZONTAL",
    },
    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.18, g = 0.18, b = 0.18, a = 1 },
        borderColor = { r = 0, g = 0, b = 0, a = 1 },
        headerFont = "Fonts\\FRIZQT__.TTF", headerFontSize = 15, headerFontFlags = "",
        font = "Fonts\\FRIZQT__.TTF", fontSize = 12, fontFlags = "",
        padding = 12,
    },
    scrollbar = {
        width = 10,
        backgroundColor = { r = 0.10, g = 0.10, b = 0.10, a = 1 },
        thumbColor = { r = 1.00, g = 1.00, b = 1.00, a = 1 },
        thumbHoverColor = { r = 1.00, g = 0.95, b = 0.10, a = 1 },
    },
    button = {
        backgroundColor = { r = 0.00, g = 0.00, b = 0.00, a = 1 },
        hoverColor = { r = 1.00, g = 0.95, b = 0.10, a = 1 },
        pressedColor = { r = 0.30, g = 0.30, b = 0.30, a = 1 },
        font = "Fonts\\FRIZQT__.TTF", fontSize = 12, fontFlags = "",
    },
    graph = {
        backgroundColor = { r = 0.10, g = 0.10, b = 0.10, a = 1 },
        gridColor = { r = 0.45, g = 0.45, b = 0.45, a = 0.5 },
        lineWidth = 3,
        damageColor = { r = 1.00, g = 0.95, b = 0.10, a = 1 },
        healingColor = { r = 1.00, g = 1.00, b = 1.00, a = 1 },
        legendFont = "Fonts\\FRIZQT__.TTF", legendFontSize = 12,
    },
}

-- Glitch: chromatic-aberration look — RGB-tinted shadow offsets and the
-- inner-glow palette is a riff on broken displays. Edges feel just slightly
-- off-register, like an LCD with a dying refresh.
Skins.list["Glitch"] = {
    name = "Glitch",
    description = "Broken-LCD aesthetic — chromatic aberration, RGB shift, dark void",
    window = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.02, g = 0.02, b = 0.04, a = 0.96 },
        border = "Interface\\Buttons\\WHITE8X8",
        borderColor = { r = 1.00, g = 0.10, b = 0.30, a = 0.85 },
        borderSize = 1, borderStyle = "thin", inset = 2, cornerRadius = 0,
    },
    titleBar = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.04, g = 0.03, b = 0.06, a = 1 },
        height = 24,
        font = "Fonts\\ARIALN.TTF", fontSize = 13, fontFlags = "OUTLINE",
        fontColor = { r = 0.95, g = 0.95, b = 1.00, a = 1 },
        style = "gradient",
        accentColor = { r = 0.10, g = 0.90, b = 1.00, a = 1 }, accentHeight = 1,
        gradientStart = { r = 0.08, g = 0.04, b = 0.10, a = 1 },
        gradientEnd   = { r = 0.02, g = 0.02, b = 0.04, a = 1 },
    },
    bar = {
        texture = "EDM Pixel", fallbackTexture = "Interface\\Buttons\\WHITE8X8",
        height = 18, spacing = 2,
        backgroundColor = { r = 0.03, g = 0.03, b = 0.06, a = 0.85 },
        font = "Fonts\\ARIALN.TTF", fontSize = 12, fontFlags = "OUTLINE",
        fontColor = { r = 1.00, g = 1.00, b = 1.00, a = 1 },
        rankFont = "Fonts\\ARIALN.TTF", rankFontSize = 10, iconSize = 16, padding = 3,
        showShadow = true,
        -- Red-cyan offset evokes chromatic aberration.
        shadowColor = { r = 1.00, g = 0.10, b = 0.30, a = 0.6 }, shadowOffset = 2,
        glowOnHover = true,
        glowColor = { r = 0.10, g = 0.90, b = 1.00, a = 0.28 },
        barStyle = "flat", borderStyle = "thin",
        borderColor = { r = 1.00, g = 0.10, b = 0.30, a = 0.4 },
        iconStyle = "square", valuePosition = "right",
        textShadow = true, classColorBg = false,
    },
    effects = {
        overlay = "rgbShift",
        overlayColor = { r = 0.10, g = 0.90, b = 1.00, a = 0.12 },
        sparkColor = { r = 1.00, g = 0.10, b = 0.30 }, sparkIntensity = 1.0,
        animSpeed = 0.08, animStyle = "stepped",
        accentTop = { r = 1.00, g = 0.10, b = 0.30, a = 0.50 },
        accentBottom = { r = 0.10, g = 0.90, b = 1.00, a = 0.55 },
        innerGlowTop = { r = 1.00, g = 0.10, b = 0.30, a = 0.18 },
        innerGlowBottom = { r = 0.10, g = 0.90, b = 1.00, a = 0.18 },
        flashColor = { r = 1, g = 1, b = 1 },
        hoverStyle = "glitch",
        iconShape = "square", valuePosition = "right", rankStyle = "hex",
        bgStyle = "solid", bgDirection = "HORIZONTAL",
    },
    tooltip = {
        background = "Interface\\Buttons\\WHITE8X8",
        backgroundColor = { r = 0.02, g = 0.02, b = 0.04, a = 0.98 },
        borderColor = { r = 1.00, g = 0.10, b = 0.30, a = 1 },
        headerFont = "Fonts\\ARIALN.TTF", headerFontSize = 12, headerFontFlags = "OUTLINE",
        font = "Fonts\\ARIALN.TTF", fontSize = 10, fontFlags = "",
        padding = 9,
    },
    scrollbar = {
        width = 5,
        backgroundColor = { r = 0.05, g = 0.03, b = 0.08, a = 0.85 },
        thumbColor = { r = 0.60, g = 0.10, b = 0.30, a = 0.95 },
        thumbHoverColor = { r = 0.10, g = 0.90, b = 1.00, a = 1 },
    },
    button = {
        backgroundColor = { r = 0.05, g = 0.04, b = 0.08, a = 1 },
        hoverColor = { r = 0.20, g = 0.08, b = 0.20, a = 1 },
        pressedColor = { r = 0.02, g = 0.02, b = 0.04, a = 1 },
        font = "Fonts\\ARIALN.TTF", fontSize = 10, fontFlags = "OUTLINE",
    },
    graph = {
        backgroundColor = { r = 0.02, g = 0.02, b = 0.04, a = 0.97 },
        gridColor = { r = 1.00, g = 0.10, b = 0.30, a = 0.20 },
        lineWidth = 1,
        damageColor = { r = 1.00, g = 0.10, b = 0.30, a = 1 },
        healingColor = { r = 0.10, g = 0.90, b = 1.00, a = 1 },
        legendFont = "Fonts\\ARIALN.TTF", legendFontSize = 10,
    },
}

-- =============================================================================
-- Procedural statusbar textures — Lua-generated gradients, no .tga needed.
-- =============================================================================
-- Creates a 1×N pixel texture by stamping a strip of vertex-colored
-- rectangles into a hidden offscreen frame, then registering it as a
-- LibSharedMedia statusbar. This lets new themes ship without artwork.
--
-- Usage:
--   Skins:CreateProceduralBar("MyBar", { {r,g,b,a}, {r,g,b,a}, ... }, "HORIZONTAL")
-- registers an "EDM Proc <name>" entry usable as bar.texture.
do
    local procFrame = CreateFrame("Frame", nil, UIParent)
    procFrame:SetSize(1, 1)
    procFrame:Hide()
    local procTextures = {}

    function Skins:CreateProceduralBar(name, stops, direction)
        if procTextures[name] then return "EDM Proc " .. name end
        if type(stops) ~= "table" or #stops < 2 then return nil end

        local W, H = 256, 8
        local strip = procFrame:CreateTexture(nil, "ARTWORK")
        strip:SetSize(W, H)
        strip:SetColorTexture(1, 1, 1, 1)
        strip:Hide()
        procTextures[name] = strip

        -- For a real exportable texture we'd need RenderTexture machinery.
        -- LSM accepts texture-paths or live frame textures via a layered hack:
        -- we register a thin proxy file path that the bar code knows to
        -- substitute. Until proxy support lands, fall back to the closest
        -- gradient sibling and store the palette for later runtime tinting.
        Skins.proceduralPalettes = Skins.proceduralPalettes or {}
        Skins.proceduralPalettes[name] = {
            stops = stops,
            direction = direction or "HORIZONTAL",
        }
        -- Map to an existing smooth gradient texture; per-bar tinting will
        -- be applied by Bars.lua when palette is present.
        local LSM_ALIAS = "EDM Smooth"
        LSM:Register("statusbar", "EDM Proc " .. name, TEXTURE_PATH .. "statusbar_smooth")
        return "EDM Proc " .. name
    end

    -- Apply a procedural palette to a statusbar widget at runtime.
    -- Called from Bars.lua when a bar's texture is "EDM Proc *".
    function Skins:ApplyProceduralTint(statusBar, name)
        local pal = Skins.proceduralPalettes and Skins.proceduralPalettes[name]
        if not pal or not statusBar then return false end
        local first = pal.stops[1]
        local last  = pal.stops[#pal.stops]
        if statusBar.SetStatusBarGradient then
            statusBar:SetStatusBarGradient(
                pal.direction or "HORIZONTAL",
                CreateColor(first[1], first[2], first[3], first[4] or 1),
                CreateColor(last[1],  last[2],  last[3],  last[4]  or 1))
            return true
        end
        -- Fallback: solid color = midpoint
        local r = (first[1] + last[1]) / 2
        local g = (first[2] + last[2]) / 2
        local b = (first[3] + last[3]) / 2
        statusBar:SetStatusBarColor(r, g, b, 1)
        return true
    end

    -- Ship a few ready-made procedural palettes.
    Skins:CreateProceduralBar("Sunset",  {{1.0,0.45,0.20,1},{0.85,0.20,0.55,1},{0.40,0.10,0.55,1}}, "HORIZONTAL")
    Skins:CreateProceduralBar("Ocean",   {{0.05,0.30,0.50,1},{0.10,0.55,0.75,1},{0.30,0.85,0.95,1}}, "HORIZONTAL")
    Skins:CreateProceduralBar("Toxic",   {{0.20,0.55,0.05,1},{0.55,0.90,0.10,1},{0.85,1.00,0.30,1}}, "HORIZONTAL")
    Skins:CreateProceduralBar("Ember",   {{0.20,0.05,0.05,1},{0.85,0.20,0.10,1},{1.00,0.55,0.15,1}}, "HORIZONTAL")
    Skins:CreateProceduralBar("Aurora",  {{0.10,0.65,0.45,1},{0.20,0.40,0.85,1},{0.65,0.25,0.80,1}}, "HORIZONTAL")
end

-- Skin API

function Skins:Get(skinName)
    return self.list[skinName or self.current] or self.list["Epic"] or self.list["Modern"]
end

local FONT_NAME_FROM_PATH = {
    ["Fonts\\FRIZQT__.TTF"] = "Friz Quadrata TT",
    ["Fonts\\ARIALN.TTF"] = "Arial Narrow",
    ["Fonts\\MORPHEUS.TTF"] = "Morpheus",
    ["Fonts\\SKURRI.TTF"] = "Skurri",
    ["Interface\\AddOns\\EpicDamageMeter\\Fonts\\LiberationSans-Bold.ttf"] = "Liberation Sans Bold",
}

function Skins:Set(skinName)
    if not self.list[skinName] then return false end
    self.current = skinName

    local p = EDM.db and EDM.db.profile
    if p then
        p.skin = skinName
        local skin = self.list[skinName]

        -- Bar settings
        if skin.bar then
            local b = skin.bar
            p.bars = p.bars or {}

            -- Core bar layout
            p.bars.texture = b.texture or "EDM Modern"
            p.bars.height = b.height or 18
            p.bars.spacing = b.spacing or 1
            p.bars.iconSize = b.iconSize or 0
            p.bars.showIcon = (b.iconSize or 0) > 0

            -- Font (write the NAME so FONT_PATHS lookup works in ApplySettings)
            local fontName = FONT_NAME_FROM_PATH[b.font]
            p.bars.font = fontName or "Friz Quadrata TT"
            p.bars.fontSize = b.fontSize or 11
            p.bars.valueFontSize = (b.fontSize or 11) - 1
            p.bars.fontFlags = b.fontFlags or "OUTLINE"

            -- Text colors (from skin font color)
            p.bars.nameTextColor = b.fontColor or { r = 1, g = 1, b = 1, a = 1 }
            p.bars.valueTextColor = b.fontColor or { r = 0.90, g = 0.92, b = 0.95, a = 1 }

            -- Bar background
            p.bars.showBarBackground = true
            p.bars.barBackgroundColor = b.backgroundColor or { r = 0.03, g = 0.03, b = 0.04, a = 0.90 }
            p.bars.classColorBackground = b.classColorBg or false

            -- Bar fill color (used when class colors are OFF)
            p.bars.barColor = b.barFillColor or { r = 0.3, g = 0.3, b = 0.7, a = 1 }

            -- Class colors (skin controls whether class colors are used)
            p.bars.useClassColors = (b.classColorBg == nil) and true or true -- always true unless skin overrides
            p.bars.classColorText = false -- let skin control via text color instead

            -- Border
            p.bars.showBarBorder = (b.borderStyle == "accent" or b.borderStyle == "thin" or b.borderStyle == "edge" or b.showBarBorder)
            p.bars.barBorderColor = b.borderColor or { r = 0.15, g = 0.15, b = 0.20, a = 0.6 }
            p.bars.barBorderThickness = b.barBorderThickness or 1
            p.bars.useClassColorBorder = b.useClassColorBorder or false
            p.bars.barFillAlpha = b.barFillAlpha or 0.85

            -- Effects
            p.bars.textShadow = b.textShadow ~= false
            p.bars.glowOnHover = b.glowOnHover ~= false
            if b.barStyle == "glossy" then
                p.bars.barOverlay = "glossy"
            elseif b.barStyle == "gradient" or b.barStyle == "textured" then
                p.bars.barOverlay = "shadow"
            else
                p.bars.barOverlay = "none"
            end

            -- Animation
            p.bars.animation = true
            p.bars.animationSpeed = 0.3
        end

        -- Effects
        if skin.effects then
            local fx = skin.effects
            p.effects = p.effects or {}
            p.effects.overlay = fx.overlay or "none"
            p.effects.overlayColor = fx.overlayColor
            p.effects.overlayColor2 = fx.overlayColor2
            p.effects.sparkColor = fx.sparkColor
            p.effects.sparkIntensity = fx.sparkIntensity or 0.6
            p.effects.animSpeed = fx.animSpeed or 0.3
            p.effects.animStyle = fx.animStyle or "smooth"
            p.effects.accentTop = fx.accentTop
            p.effects.accentBottom = fx.accentBottom
            p.effects.accentLeft = fx.accentLeft
            p.effects.innerGlowTop = fx.innerGlowTop
            p.effects.innerGlowBottom = fx.innerGlowBottom
            p.effects.flashColor = fx.flashColor
            p.effects.hoverStyle = fx.hoverStyle or "glow"
            -- Layout properties
            p.effects.iconShape = fx.iconShape or "square"
            p.effects.valuePosition = fx.valuePosition or "right"
            p.effects.rankStyle = fx.rankStyle or "number"
            p.effects.bgStyle = fx.bgStyle or "gradient"
            p.effects.bgDirection = fx.bgDirection or "VERTICAL"
            -- Override bar overlay with effects overlay
            p.bars.barOverlay = fx.overlay or p.bars.barOverlay or "none"
            p.bars.animationSpeed = fx.animSpeed or 0.3
        end

        -- Window
        if skin.window then
            local w = skin.window
            p.window = p.window or {}
            p.window.backgroundColor = w.backgroundColor
            p.window.borderColor = w.borderColor
            p.window.borderThickness = w.borderSize or 1
            p.window.showBorder = (w.borderStyle ~= "none")
            p.window.showBackground = true
        end

        -- Title bar
        if skin.titleBar then
            local tb = skin.titleBar
            p.titleBar = p.titleBar or {}
            -- `show` is the user's own choice and is left alone: forcing it
            -- on here brought a hidden title bar back every time a skin was
            -- picked (and once for everyone, via the one-time switch to Nova).
            p.titleBar.height = tb.height or 22
            p.titleBar.color = tb.backgroundColor
            p.titleBar.font = FONT_NAME_FROM_PATH[tb.font] or "Friz Quadrata TT"
            p.titleBar.fontColor = tb.fontColor
            p.titleBar.fontSize = tb.fontSize or 10
            p.titleBar.showAccentLine = (tb.accentHeight or 0) > 0
            p.titleBar.accentColor = tb.accentColor
        end

        -- Status bar
        if skin.window then
            p.statusBar = p.statusBar or {}
            -- Same as the title bar: whether it is shown is the user's call.
            p.statusBar.height = 14
            -- Status bar color = slightly lighter than window background
            local wbg = skin.window.backgroundColor or { r = 0.05, g = 0.05, b = 0.07 }
            p.statusBar.color = { r = wbg.r + 0.02, g = wbg.g + 0.02, b = wbg.b + 0.03, a = 0.92 }
            -- Status bar font color = skin bar font color but dimmer
            local bfc = (skin.bar and skin.bar.fontColor) or { r = 0.45, g = 0.50, b = 0.58 }
            p.statusBar.fontColor = { r = bfc.r * 0.6, g = bfc.g * 0.6, b = bfc.b * 0.6, a = 1 }
            p.statusBar.fontSize = 8
        end

        -- Colors
        p.colors = p.colors or {}
        p.colors.useClassColors = true
        p.colors.classColorBars = true
        p.colors.classColorText = false
        p.colors.classColorBackground = (skin.bar and skin.bar.classColorBg) or false
        p.colors.useRankColors = false
        p.colors.selfHighlightColor = { r = 1, g = 1, b = 1, a = 0.15 }

        -- Tooltip
        if skin.tooltip then
            local tt = skin.tooltip
            p.tooltip = p.tooltip or {}
            p.tooltip.font = FONT_NAME_FROM_PATH[tt.font] or FONT_NAME_FROM_PATH[tt.headerFont] or "Friz Quadrata TT"
            p.tooltip.fontSize = tt.fontSize or 10
            p.tooltip.headerFontSize = tt.headerFontSize or 12
            p.tooltip.backgroundColor = tt.backgroundColor
            p.tooltip.borderColor = tt.borderColor
            -- Derive header/text/value colors from skin palette
            local accent = (skin.titleBar and skin.titleBar.accentColor) or { r = 0.35, g = 0.65, b = 1.0 }
            p.tooltip.headerColor = { r = accent.r, g = accent.g, b = accent.b, a = 1 }
            local bfc = (skin.bar and skin.bar.fontColor) or { r = 0.90, g = 0.90, b = 0.90 }
            p.tooltip.textColor = { r = bfc.r, g = bfc.g, b = bfc.b, a = 1 }
            p.tooltip.valueColor = { r = accent.r * 0.8 + 0.2, g = accent.g * 0.8 + 0.2, b = accent.b * 0.8 + 0.2, a = 1 }
            p.tooltip.showSpellIcons = true
            p.tooltip.maxSpells = 6
        end
    end

    -- Trigger skin update (ApplySettings now includes InvalidateBarCache + UpdateAll)
    if EDM.UI then
        EDM.UI:ApplySettings()
    end
    return true
end

function Skins:GetList()
    local list = {}
    for name, skin in pairs(self.list) do
        table.insert(list, { name = name, description = skin.description })
    end
    -- Sort alphabetically
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

function Skins:GetSkinNames()
    local names = {}
    for name in pairs(self.list) do
        names[name] = name
    end
    return names
end

function Skins:ApplyBackground(frame, skinName)
    local skin = self:Get(skinName)
    if not skin or not skin.window then return end

    local w = skin.window

    -- Set backdrop
    if frame.SetBackdrop then
        local edgeFile = w.border
        local edgeSize = w.borderSize or 16

        -- For "none" border style, suppress the edge entirely
        if w.borderStyle == "none" then
            edgeFile = nil
            edgeSize = 0
        end

        local backdrop = {
            bgFile = w.background,
            edgeFile = edgeFile,
            tile = true,
            tileSize = 16,
            edgeSize = edgeSize,
            insets = {
                left = w.inset or 4,
                right = w.inset or 4,
                top = w.inset or 4,
                bottom = w.inset or 4
            }
        }
        frame:SetBackdrop(backdrop)
        frame:SetBackdropColor(w.backgroundColor.r, w.backgroundColor.g, w.backgroundColor.b, w.backgroundColor.a)
        if edgeFile then
            frame:SetBackdropBorderColor(w.borderColor.r, w.borderColor.g, w.borderColor.b, w.borderColor.a)
        end
    end

    -- Apply glow border effect if requested
    if w.borderStyle == "glow" and not frame._edmGlowBorder then
        frame._edmGlowBorder = true
        local glow = frame:CreateTexture(nil, "OVERLAY")
        glow:SetColorTexture(w.borderColor.r, w.borderColor.g, w.borderColor.b, w.borderColor.a * 0.3)
        glow:SetPoint("TOPLEFT", frame, "TOPLEFT", -2, 2)
        glow:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 2, -2)
        glow:SetBlendMode("ADD")
        frame._edmGlowTexture = glow
    end
end

function Skins:ApplyTitleBar(frame, fontString, skinName)
    local skin = self:Get(skinName)
    if not skin or not skin.titleBar then return end

    local tb = skin.titleBar

    -- Set background
    if frame.texture then
        frame.texture:SetColorTexture(tb.backgroundColor.r, tb.backgroundColor.g, tb.backgroundColor.b, tb.backgroundColor.a)
    end

    -- Apply gradient if style calls for it
    if tb.style == "gradient" and tb.gradientStart and tb.gradientEnd and frame.texture then
        EDM_SG(frame.texture, "HORIZONTAL",
            tb.gradientStart.r, tb.gradientStart.g, tb.gradientStart.b, tb.gradientStart.a or 1,
            tb.gradientEnd.r, tb.gradientEnd.g, tb.gradientEnd.b, tb.gradientEnd.a or 1)
    end

    -- Apply accent line if configured
    if tb.accentHeight and tb.accentHeight > 0 and tb.accentColor and not frame._edmAccentLine then
        local accent = frame:CreateTexture(nil, "OVERLAY")
        accent:SetColorTexture(tb.accentColor.r, tb.accentColor.g, tb.accentColor.b, tb.accentColor.a)
        accent:SetHeight(tb.accentHeight)
        accent:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
        accent:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
        frame._edmAccentLine = accent
    end

    -- Set font
    if fontString then
        EDM_SF(fontString, tb.font, tb.fontSize, tb.fontFlags)
        fontString:SetTextColor(tb.fontColor.r, tb.fontColor.g, tb.fontColor.b, tb.fontColor.a)
    end
end

-- Bar decorations (accents, inner glow, top shine). Texture/font/colors are in ApplySettings.
function Skins:ApplyBar(statusBar, nameText, valueText, skinName)
    local skin = self:Get(skinName)
    if not skin then return end

    local b = skin.bar or {}
    local fx = skin.effects or {}
    local bar = statusBar:GetParent()  -- the main bar frame

    -- Hide legacy overlays
    if statusBar._edmGlossOverlay then statusBar._edmGlossOverlay:Hide() end
    if statusBar._edmShadowOverlay then statusBar._edmShadowOverlay:Hide() end

    -- ── Accent lines (top / bottom / left) ──────────────────

    -- Top accent (2px for visibility)
    if fx.accentTop then
        if not bar._edmAccentTop then
            local t = bar:CreateTexture(nil, "OVERLAY", nil, 3)
            t:SetHeight(2)
            t:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
            t:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
            bar._edmAccentTop = t
        end
        local c = fx.accentTop
        bar._edmAccentTop:SetHeight(2)
        bar._edmAccentTop:SetColorTexture(c.r, c.g, c.b, c.a)
        bar._edmAccentTop:Show()
    elseif bar._edmAccentTop then
        bar._edmAccentTop:Hide()
    end

    -- Bottom accent (2px for visibility)
    local botAccent = fx.accentBottom or (b.borderStyle == "accent" and b.borderColor)
    if botAccent then
        if not bar._edmAccentBot then
            local t = bar:CreateTexture(nil, "OVERLAY", nil, 3)
            t:SetHeight(2)
            t:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
            t:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
            bar._edmAccentBot = t
        end
        bar._edmAccentBot:SetHeight(2)
        bar._edmAccentBot:SetColorTexture(botAccent.r, botAccent.g, botAccent.b, botAccent.a or 0.3)
        bar._edmAccentBot:Show()
    elseif bar._edmAccentBot then
        bar._edmAccentBot:Hide()
    end
    -- Hide old statusBar-parented accent if it exists
    if statusBar._edmBarAccent then statusBar._edmBarAccent:Hide() end

    -- Left accent strip (3px for visibility)
    if fx.accentLeft then
        if not bar._edmAccentLeft then
            local t = bar:CreateTexture(nil, "OVERLAY", nil, 3)
            t:SetWidth(3)
            t:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
            t:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
            bar._edmAccentLeft = t
        end
        local c = fx.accentLeft
        bar._edmAccentLeft:SetWidth(3)
        bar._edmAccentLeft:SetColorTexture(c.r, c.g, c.b, c.a)
        bar._edmAccentLeft:Show()
    elseif bar._edmAccentLeft then
        bar._edmAccentLeft:Hide()
    end

    -- ── Inner glow (gradient strips from top/bottom) ─────────

    -- Inner glow from top (fades downward — 60% of bar height)
    if fx.innerGlowTop then
        if not bar._edmGlowTop then
            local t = bar:CreateTexture(nil, "ARTWORK", nil, 3)
            t:SetHeight(math.max(8, math.floor((b.height or 18) * 0.6)))
            t:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
            t:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
            t:SetTexture("Interface\\Buttons\\WHITE8X8")
            t:SetBlendMode("ADD")
            bar._edmGlowTop = t
        end
        local c = fx.innerGlowTop
        EDM_SG(bar._edmGlowTop, "VERTICAL", c.r, c.g, c.b, 0, c.r, c.g, c.b, c.a)
        bar._edmGlowTop:SetHeight(math.max(8, math.floor((b.height or 18) * 0.6)))
        bar._edmGlowTop:Show()
    elseif bar._edmGlowTop then
        bar._edmGlowTop:Hide()
    end

    -- Inner glow from bottom (fades upward — 60% of bar height)
    if fx.innerGlowBottom then
        if not bar._edmGlowBot then
            local t = bar:CreateTexture(nil, "ARTWORK", nil, 3)
            t:SetHeight(math.max(8, math.floor((b.height or 18) * 0.6)))
            t:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
            t:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
            t:SetTexture("Interface\\Buttons\\WHITE8X8")
            t:SetBlendMode("ADD")
            bar._edmGlowBot = t
        end
        local c = fx.innerGlowBottom
        EDM_SG(bar._edmGlowBot, "VERTICAL", c.r, c.g, c.b, c.a, c.r, c.g, c.b, 0)
        bar._edmGlowBot:SetHeight(math.max(8, math.floor((b.height or 18) * 0.6)))
        bar._edmGlowBot:Show()
    elseif bar._edmGlowBot then
        bar._edmGlowBot:Hide()
    end

    -- ── Flash color override ─────────────────────────────────
    if fx.flashColor and bar._flashOverlay then
        local fr, fg, fb = EDM.Utils.RGBA(fx.flashColor, 1, 1, 1, 0)
        bar._flashOverlay:SetColorTexture(fr, fg, fb, 0)
    end

    -- ── Spark color/intensity override ───────────────────────
    if bar._spark then
        if fx.sparkColor then
            local sr, sg, sb = EDM.Utils.RGBA(fx.sparkColor, 1, 1, 1, 1)
            bar._spark:SetVertexColor(sr, sg, sb, 1)
        end
        bar._edmSparkIntensity = fx.sparkIntensity or 0.6
    end

    -- ── Animation style override ─────────────────────────────
    bar._edmAnimStyle = fx.animStyle or "smooth"
    bar._animSpeed = fx.animSpeed or 0.3

    -- ── Hover style ──────────────────────────────────────────
    bar._edmHoverStyle = fx.hoverStyle or "glow"

    -- ── Legacy top highlight for non-flat bars (if no explicit accentTop) ──
    if not fx.accentTop and b.barStyle ~= "flat" then
        if not statusBar._edmTopHighlight then
            local topHL = statusBar:CreateTexture(nil, "OVERLAY")
            topHL:SetColorTexture(1, 1, 1, 0.06)
            topHL:SetHeight(1)
            topHL:SetPoint("TOPLEFT", statusBar, "TOPLEFT", 0, 0)
            topHL:SetPoint("TOPRIGHT", statusBar, "TOPRIGHT", 0, 0)
            statusBar._edmTopHighlight = topHL
        end
        statusBar._edmTopHighlight:Show()
    elseif statusBar._edmTopHighlight then
        statusBar._edmTopHighlight:Hide()
    end
end

function Skins:GetBarSettings(skinName)
    local skin = self:Get(skinName)
    if skin and skin.bar then
        return skin.bar
    end
    return self.list["Modern"].bar
end

function Skins:GetTooltipSettings(skinName)
    local skin = self:Get(skinName)
    if skin and skin.tooltip then
        return skin.tooltip
    end
    return self.list["Modern"].tooltip
end

function Skins:GetGraphSettings(skinName)
    local skin = self:Get(skinName)
    if skin and skin.graph then
        return skin.graph
    end
    return self.list["Modern"].graph
end

function Skins:CreateGradient(frame, startColor, endColor, orientation)
    local tex = frame:CreateTexture(nil, "BACKGROUND")
    tex:SetAllPoints()
    EDM_SG(tex, orientation or "VERTICAL",
        startColor.r, startColor.g, startColor.b, startColor.a or 1,
        endColor.r, endColor.g, endColor.b, endColor.a or 1)
    return tex
end

function Skins:ApplyHighlight(frame, color)
    if not frame.highlight then
        frame.highlight = frame:CreateTexture(nil, "HIGHLIGHT")
        frame.highlight:SetAllPoints()
    end
    -- Use custom highlight texture if available, fallback to solid color
    if self.textures and self.textures.highlightBar then
        frame.highlight:SetTexture(self.textures.highlightBar)
        frame.highlight:SetVertexColor(color.r, color.g, color.b, (color.a or 0.1) * 3)
    else
        frame.highlight:SetColorTexture(color.r, color.g, color.b, color.a or 0.1)
    end
end

function Skins:CreateSeparator(parent)
    local sep = parent:CreateTexture(nil, "OVERLAY")
    if self.textures and self.textures.separator then
        sep:SetTexture(self.textures.separator)
    else
        sep:SetColorTexture(0.3, 0.3, 0.4, 0.4)
    end
    sep:SetHeight(2)
    return sep
end

function Skins:Initialize()
    if EDM.db and EDM.db.profile and EDM.db.profile.skin then
        -- Migrate old skin names that no longer exist
        local savedSkin = EDM.db.profile.skin
        if not self.list[savedSkin] then
            -- Map removed skins to closest replacement
            local migrations = {
                ["Dark"] = "Modern",
                ["Recount"] = "Classic WoW",
                ["Skada"] = "ElvUI",
                ["Classic"] = "Classic WoW",
            }
            savedSkin = migrations[savedSkin] or "Epic"
            EDM.db.profile.skin = savedSkin
        end
        self.current = savedSkin
    end
end
