--[[
    EpicDamageMeter – Constants
    Display modes, class colors, school colors, default profile settings.
    Loaded first; everything else reads from EDM.Constants.
]]

local ADDON_NAME, EDM = ...

local _, _, _, tocVersion = GetBuildInfo()
EDM.tocVersion = tocVersion

-- Client detection: only Midnight (12.x) is true Retail.
-- TBC Anniversary, MoP Remix, Wrath, Classic Era are all "Classic" clients
-- even though some share the Retail engine and APIs.
EDM.isRetail   = (tocVersion >= 120000)                           -- Midnight 12.1.0+
EDM.isClassic  = not EDM.isRetail                                 -- everything else
EDM.isVanilla  = (tocVersion >= 11500 and tocVersion < 20000)     -- Classic Era / SoD 1.15.9, and Forever
-- Forever ("Classic+", 1.60.x) is a 1.x client, so it lands inside the
-- isVanilla range above and every Classic path -- combat log included -- is
-- already right for it. This flag exists only so the diagnostics can name it
-- instead of calling it Classic Era. Its manifest suffix is _Camelot.
EDM.isForever  = (tocVersion >= 16000 and tocVersion < 20000)     -- Forever 1.60.1
EDM.isTBC      = (tocVersion >= 20000 and tocVersion < 30000)     -- TBC Anniversary 2.5.5
EDM.isWrath    = (tocVersion >= 30000 and tocVersion < 40000)     -- Wrath Titan Reforged 3.80.2
EDM.isCata     = (tocVersion >= 40000 and tocVersion < 50000)     -- Cata 4.x
EDM.isMoP      = (tocVersion >= 50000 and tocVersion < 60000)     -- MoP Classic 5.5.3
-- M+ only exists in Retail (Midnight); hide M+ features on all other clients
EDM.hasMythicPlus = EDM.isRetail

-- Which source feeds the meter on this client. Decided by CAPABILITY, not by
-- version number, because the version number turned out to be the wrong
-- question.
--
-- Retail 12.0 took COMBAT_LOG_EVENT_UNFILTERED away from addons: the client
-- refuses the registration and raises ADDON_ACTION_FORBIDDEN, which no pcall
-- can stop because the block happens below Lua. That much was known.
--
-- Forever is the case that broke the old rule. It is a 1.x client, so
-- "not Retail" put it on the combat log path -- but it runs the MODERN engine
-- and CombatLogGetCurrentEventInfo does not exist there at all. The parser
-- reads every event through that function inside a pcall, so the pcall
-- returned false and each event was dropped one line later without a word:
-- combat was detected, durations were right, segments were saved, and every
-- damage number stayed zero. Confirmed on the 1.60.1 beta with /edm diag --
-- "CombatLogGetCurrentEventInfo MISSING" and "Combat log events: none
-- received" even during a fight, while C_DamageMeter offered the two session
-- functions the render path needs.
--
-- The condition below is deliberately shaped so nothing changes on the
-- clients that already worked: Retail keeps its answer from isRetail, and any
-- client that still has the read function stays on the combat log.
--
-- Forever is decided by its build as well, the way the reference does it (its
-- "no combat log" flag is `build >= 120000 or Forever`): if a later client
-- still carried the read function as a leftover, testing for it alone would
-- send Forever back to the combat log, whose registration is refused there.
EDM.useMeterAPI = EDM.isRetail
    or ((EDM.isForever or CombatLogGetCurrentEventInfo == nil)
        and C_DamageMeter ~= nil
        and type(C_DamageMeter.GetCombatSessionFromType) == "function")

-- Every CLEU registration must be gated on this, exactly like the reference
-- meter gates its own parser frame on a build check.
EDM.hasCombatLog = not EDM.useMeterAPI

EDM.Constants = {}
local C = EDM.Constants

C.ADDON_NAME = "EpicDamageMeter"
C.ADDON_SHORT = "EDM"
C.VERSION = "2.63.8"

-- Brand: one palette and one wordmark, taken from the addon's logo (the
-- flame, sword and rising bars on navy, "DAMAGE" in orange-gold, "METER" in
-- silver). Every place that shows the name or a brand colour reads it from
-- here, so the addon never again carries several logos and colour sets.
C.BRAND = {
    orange = { r = 1.00, g = 0.42, b = 0.10 },   -- the flame
    gold   = { r = 1.00, g = 0.76, b = 0.20 },   -- the swoosh, the lettering's light
    silver = { r = 0.85, g = 0.87, b = 0.91 },   -- "METER"
    navy   = { r = 0.05, g = 0.09, b = 0.19 },   -- the badge
}
C.BRAND_HEX = { orange = "ff6b1a", gold = "ffc233", silver = "d8dee9" }

-- Default font: Liberation Sans Bold (Fonts/, SIL Open Font License, licence
-- file beside it) -- a free font drawn to Arial's metrics, so it reads as
-- Arial Bold, which itself may not be shipped. It covers Latin and Cyrillic.
-- Chinese and Korean clients have neither its glyphs nor a use for it; they
-- keep the game font, which those clients map to their own script.
local CJK_CLIENT = { zhCN = true, zhTW = true, koKR = true }
C.FONT_IS_CJK = CJK_CLIENT[GetLocale and GetLocale() or ""] or false
C.BRAND_FONT_NAME = "Liberation Sans Bold"
C.BRAND_FONT_PATH = "Interface\\AddOns\\EpicDamageMeter\\Fonts\\LiberationSans-Bold.ttf"
C.DEFAULT_FONT_NAME = C.FONT_IS_CJK and "Friz Quadrata TT" or C.BRAND_FONT_NAME
C.DEFAULT_FONT_PATH = C.FONT_IS_CJK and "Fonts\\ARIALN.TTF" or C.BRAND_FONT_PATH

-- The name as shown in the addon. "short" for title bars and buttons,
-- otherwise the full name.
function C.Wordmark(short)
    local h = C.BRAND_HEX
    if short then
        return "|cff" .. h.gold .. "Epic|r |cff" .. h.orange .. "DM|r"
    end
    return "|cff" .. h.gold .. "Epic|r |cff" .. h.orange .. "Damage|r |cff" .. h.silver .. "Meter|r"
end

-- Display Modes (All 17 - Classic superset; Retail uses a subset via DISPLAY_MODE_ORDER)
C.DISPLAY_MODE = {
    -- Damage
    DAMAGE_DONE = 1,
    DPS = 2,
    DAMAGE_TAKEN = 3,
    FRIENDLY_FIRE = 4,
    -- Healing
    HEALING_DONE = 5,
    HPS = 6,
    OVERHEALING = 7,
    HEALING_TAKEN = 8,
    ABSORBS = 9,
    ABSORBS_DONE = 10,
    -- Utility
    DEATHS = 11,
    INTERRUPTS = 12,
    DISPELS = 13,
    CC_BREAKS = 14,
    RESURRECTS = 15,
    -- Misc
    THREAT = 16,
    ACTIVITY = 17,
    ENEMY_DAMAGE_TAKEN = 18,
    AVOIDABLE_DAMAGE_TAKEN = 19,
    POTIONS = 20,
    CASTS = 21,
    -- Resources (SPELL_ENERGIZE) — Classic-family only; Retail 12.0 CLEU is
    -- restricted and C_DamageMeter exposes no resource data. Mirrors the
    -- reference meter's energy sub-attributes exactly (mana/rage/energy/runic).
    MANA_GAINED = 23,
    RAGE_GAINED = 24,
    ENERGY_GAINED = 25,
    RUNIC_POWER_GAINED = 26,
    -- Extra CLEU-based metrics (Classic-family only)
    KILLING_BLOWS = 28,         -- enemies killed, tallied per enemy name
    ABSORBED_HEALING = 29,      -- healing eaten by heal-absorb shields (healDenied)
    BUFF_UPTIME = 30,           -- total time buffs cast by the actor were active
    DEBUFF_UPTIME = 31,         -- total time debuffs cast by the actor were active
    VOIDZONE_DAMAGE = 32,       -- hostile debuffs on the group: uptime + damage
    DAMAGE_TAKEN_BY_SPELL = 33, -- damage the group took, one row per spell (aggregated)
    ENEMY_HEALING = 34,         -- healing done by enemy NPCs
    OTHER_RESOURCES = 35,       -- class resources gained (combo points, chi, holy power, runes…)
    ALTERNATE_POWER = 36,       -- encounter alternate power gained
    DEFENSIVE_COOLDOWNS = 37,   -- defensive cooldown casts
}

-- Power type numbers as delivered by SPELL_ENERGIZE's CLEU payload
-- (identical to Enum.PowerType on every client). Only the "real" regen
-- powers are tracked; class resources like combo points are ignored.
C.POWER_TYPE = {
    MANA = 0,
    RAGE = 1,
    ENERGY = 3,
    RUNIC_POWER = 6,
}
-- Maps a display mode to the power type it filters on.
C.RESOURCE_MODE_POWER = {
    [23] = 0,  -- MANA_GAINED
    [24] = 1,  -- RAGE_GAINED
    [25] = 3,  -- ENERGY_GAINED
    [26] = 6,  -- RUNIC_POWER_GAINED
}

-- Display Mode Names (all 17)
C.DISPLAY_MODE_NAMES = {
    [C.DISPLAY_MODE.DAMAGE_DONE] = "Damage Done",
    [C.DISPLAY_MODE.DPS] = "DPS",
    [C.DISPLAY_MODE.DAMAGE_TAKEN] = "Damage Taken",
    [C.DISPLAY_MODE.FRIENDLY_FIRE] = "Friendly Fire",
    [C.DISPLAY_MODE.HEALING_DONE] = "Healing Done",
    [C.DISPLAY_MODE.HPS] = "HPS",
    [C.DISPLAY_MODE.OVERHEALING] = "Overhealing",
    [C.DISPLAY_MODE.HEALING_TAKEN] = "Healing Received",
    [C.DISPLAY_MODE.ABSORBS] = "Absorbs Done",
    [C.DISPLAY_MODE.ABSORBS_DONE] = "Absorbs Received",
    [C.DISPLAY_MODE.DEATHS] = "Deaths",
    [C.DISPLAY_MODE.INTERRUPTS] = "Interrupts",
    [C.DISPLAY_MODE.DISPELS] = "Dispels",
    [C.DISPLAY_MODE.CC_BREAKS] = "CC Breaks",
    [C.DISPLAY_MODE.RESURRECTS] = "Resurrects",
    [C.DISPLAY_MODE.THREAT] = "Threat",
    [C.DISPLAY_MODE.ACTIVITY] = "Activity",
    [C.DISPLAY_MODE.ENEMY_DAMAGE_TAKEN] = "Enemy Damage Taken",
    [C.DISPLAY_MODE.AVOIDABLE_DAMAGE_TAKEN] = "Avoidable Damage Taken",
    [C.DISPLAY_MODE.POTIONS] = "Potions",
    [C.DISPLAY_MODE.CASTS] = "Casts",
    [C.DISPLAY_MODE.MANA_GAINED] = "Mana Gained",
    [C.DISPLAY_MODE.RAGE_GAINED] = "Rage Generated",
    [C.DISPLAY_MODE.ENERGY_GAINED] = "Energy Generated",
    [C.DISPLAY_MODE.RUNIC_POWER_GAINED] = "Runic Power Generated",
    [C.DISPLAY_MODE.KILLING_BLOWS] = "Killing Blows",
    [C.DISPLAY_MODE.ABSORBED_HEALING] = "Absorbed Healing",
    [C.DISPLAY_MODE.BUFF_UPTIME] = "Buff Uptime",
    [C.DISPLAY_MODE.DEBUFF_UPTIME] = "Debuff Uptime",
    [C.DISPLAY_MODE.VOIDZONE_DAMAGE] = "Auras & Void Zones",
    [C.DISPLAY_MODE.DAMAGE_TAKEN_BY_SPELL] = "Damage Taken by Spell",
    [C.DISPLAY_MODE.ENEMY_HEALING] = "Enemy Healing Done",
    [C.DISPLAY_MODE.OTHER_RESOURCES] = "Other Resources",
    [C.DISPLAY_MODE.ALTERNATE_POWER] = "Alternate Power",
    [C.DISPLAY_MODE.DEFENSIVE_COOLDOWNS] = "Defensive Cooldowns",
}

-- Ordered list of display modes for cycling (differs by client)
-- Keyed on the data source, not on Retail: a client fed by the meter API can
-- only fill the modes that API supports, whichever client it is.
if EDM.useMeterAPI then
    -- only the 9 modes supported by C_DamageMeter
    C.DISPLAY_MODE_ORDER = {
        C.DISPLAY_MODE.DAMAGE_DONE,
        C.DISPLAY_MODE.DPS,
        C.DISPLAY_MODE.DAMAGE_TAKEN,
        C.DISPLAY_MODE.HEALING_DONE,
        C.DISPLAY_MODE.HPS,
        C.DISPLAY_MODE.ABSORBS,
        C.DISPLAY_MODE.DEATHS,
        C.DISPLAY_MODE.INTERRUPTS,
        C.DISPLAY_MODE.DISPELS,
        C.DISPLAY_MODE.THREAT,
        C.DISPLAY_MODE.ENEMY_DAMAGE_TAKEN,
        C.DISPLAY_MODE.AVOIDABLE_DAMAGE_TAKEN,
        C.DISPLAY_MODE.POTIONS,
        C.DISPLAY_MODE.CASTS,
        C.DISPLAY_MODE.OVERHEALING,
    }
else
    -- Classic-family: exactly the reference meter's attribute set (31 modes,
    -- grouped Damage / Healing / Energy / Misc). Threat, Casts, Activity and
    -- Absorbs-Received are deliberately absent — the reference has no such
    -- attributes.
    C.DISPLAY_MODE_ORDER = {
        -- Damage
        C.DISPLAY_MODE.DAMAGE_DONE,
        C.DISPLAY_MODE.DPS,
        C.DISPLAY_MODE.DAMAGE_TAKEN,
        C.DISPLAY_MODE.FRIENDLY_FIRE,
        C.DISPLAY_MODE.KILLING_BLOWS,
        C.DISPLAY_MODE.ENEMY_DAMAGE_TAKEN,
        C.DISPLAY_MODE.VOIDZONE_DAMAGE,
        C.DISPLAY_MODE.DAMAGE_TAKEN_BY_SPELL,
        C.DISPLAY_MODE.AVOIDABLE_DAMAGE_TAKEN,
        -- Healing
        C.DISPLAY_MODE.HEALING_DONE,
        C.DISPLAY_MODE.HPS,
        C.DISPLAY_MODE.OVERHEALING,
        C.DISPLAY_MODE.HEALING_TAKEN,
        C.DISPLAY_MODE.ENEMY_HEALING,
        C.DISPLAY_MODE.ABSORBS,
        C.DISPLAY_MODE.ABSORBED_HEALING,
        C.DISPLAY_MODE.POTIONS,
        -- Energy / Resources
        C.DISPLAY_MODE.MANA_GAINED,
        C.DISPLAY_MODE.RAGE_GAINED,
        C.DISPLAY_MODE.ENERGY_GAINED,
        C.DISPLAY_MODE.RUNIC_POWER_GAINED,
        C.DISPLAY_MODE.OTHER_RESOURCES,
        C.DISPLAY_MODE.ALTERNATE_POWER,
        -- Misc
        C.DISPLAY_MODE.CC_BREAKS,
        C.DISPLAY_MODE.RESURRECTS,
        C.DISPLAY_MODE.INTERRUPTS,
        C.DISPLAY_MODE.DISPELS,
        C.DISPLAY_MODE.DEATHS,
        C.DISPLAY_MODE.DEFENSIVE_COOLDOWNS,
        C.DISPLAY_MODE.BUFF_UPTIME,
        C.DISPLAY_MODE.DEBUFF_UPTIME,
    }
end

-- Resource generation events (Classic-family only).
C.ENERGIZE_EVENTS = {
    ["SPELL_ENERGIZE"] = true,
    ["SPELL_PERIODIC_ENERGIZE"] = true,
}

-- Segment Types
C.SEGMENT_TYPE = {
    CURRENT = 1,
    OVERALL = 2,
    BOSS = 3,
    TRASH = 4,
}

-- CLEU event lookup tables — needed by Parser_Classic:OnCombatLogEvent().
-- On Classic, CLEU is the primary data source.
-- On Retail 12.0, CLEU still fires in PvE and feeds the database for the
-- fallback rendering path. In PvP, safeNum() returns nil for SecretValues
-- so those events are silently skipped. The event NAME tables below are just
-- string lookups — nothing "protected" about defining them.
C.DAMAGE_EVENTS = {
    ["SWING_DAMAGE"] = true,
    ["RANGE_DAMAGE"] = true,
    ["SPELL_DAMAGE"] = true,
    ["SPELL_PERIODIC_DAMAGE"] = true,
    ["DAMAGE_SHIELD"] = true,
    ["DAMAGE_SPLIT"] = true,
    ["ENVIRONMENTAL_DAMAGE"] = true,
}

C.HEAL_EVENTS = {
    ["SPELL_HEAL"] = true,
    ["SPELL_PERIODIC_HEAL"] = true,
}

C.ABSORB_EVENTS = {
    ["SPELL_ABSORBED"] = true,
}

C.MISS_EVENTS = {
    ["SWING_MISSED"] = true,
    ["RANGE_MISSED"] = true,
    ["SPELL_MISSED"] = true,
    ["SPELL_PERIODIC_MISSED"] = true,
    ["DAMAGE_SHIELD_MISSED"] = true,
}

C.DEATH_EVENTS = {
    ["UNIT_DIED"] = true,
    ["UNIT_DESTROYED"] = true,
    ["UNIT_DISSIPATES"] = true,
}

C.INTERRUPT_EVENTS = {
    ["SPELL_INTERRUPT"] = true,
}

C.DISPEL_EVENTS = {
    ["SPELL_DISPEL"] = true,
    ["SPELL_STOLEN"] = true,
    ["SPELL_DISPEL_FAILED"] = true,
}

C.AURA_EVENTS = {
    ["SPELL_AURA_APPLIED"] = true,
    ["SPELL_AURA_REMOVED"] = true,
    ["SPELL_AURA_APPLIED_DOSE"] = true,
    ["SPELL_AURA_REMOVED_DOSE"] = true,
    ["SPELL_AURA_REFRESH"] = true,
    -- SPELL_AURA_BROKEN / _BROKEN_SPELL are deliberately NOT here: the parser
    -- tests this table first, so they would never reach the CC-break branch.
}

C.CAST_EVENTS = {
    ["SPELL_CAST_START"] = true,
    ["SPELL_CAST_SUCCESS"] = true,
    ["SPELL_CAST_FAILED"] = true,
}

C.MISS_TYPES = {
    ABSORB = "ABSORB",
    BLOCK = "BLOCK",
    DEFLECT = "DEFLECT",
    DODGE = "DODGE",
    EVADE = "EVADE",
    IMMUNE = "IMMUNE",
    MISS = "MISS",
    PARRY = "PARRY",
    REFLECT = "REFLECT",
    RESIST = "RESIST",
}

C.UNIT_FLAGS = {
    AFFILIATION_MINE = 0x00000001,
    AFFILIATION_PARTY = 0x00000002,
    AFFILIATION_RAID = 0x00000004,
    AFFILIATION_OUTSIDER = 0x00000008,
    REACTION_FRIENDLY = 0x00000010,
    REACTION_NEUTRAL = 0x00000020,
    REACTION_HOSTILE = 0x00000040,
    CONTROL_PLAYER = 0x00000100,
    CONTROL_NPC = 0x00000200,
    TYPE_PLAYER = 0x00000400,
    TYPE_NPC = 0x00000800,
    TYPE_PET = 0x00001000,
    TYPE_GUARDIAN = 0x00002000,
    TYPE_OBJECT = 0x00004000,
}

-- Shared constants

-- Class Colors (Blizzard standard)
C.CLASS_COLORS = {
    WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
    PALADIN = { r = 0.96, g = 0.55, b = 0.73 },
    HUNTER = { r = 0.67, g = 0.83, b = 0.45 },
    ROGUE = { r = 1.00, g = 0.96, b = 0.41 },
    PRIEST = { r = 1.00, g = 1.00, b = 1.00 },
    DEATHKNIGHT = { r = 0.77, g = 0.12, b = 0.23 },
    SHAMAN = { r = 0.00, g = 0.44, b = 0.87 },
    MAGE = { r = 0.25, g = 0.78, b = 0.92 },
    WARLOCK = { r = 0.53, g = 0.53, b = 0.93 },
    MONK = { r = 0.00, g = 1.00, b = 0.60 },
    DRUID = { r = 1.00, g = 0.49, b = 0.04 },
    DEMONHUNTER = { r = 0.64, g = 0.19, b = 0.79 },
    EVOKER = { r = 0.20, g = 0.58, b = 0.50 },
    -- Default
    UNKNOWN = { r = 0.6, g = 0.6, b = 0.6 },
    ENEMY = { r = 0.9, g = 0.2, b = 0.2 },
    PET = { r = 0.3, g = 0.65, b = 0.3 },
    NPC = { r = 0.8, g = 0.2, b = 0.2 },
}

-- Class Icons (fileDataIDs — works on all WoW clients, avoids path issues)
C.CLASS_ICONS = {
    WARRIOR       = 626008,
    PALADIN       = 626003,
    HUNTER        = 626000,
    ROGUE         = 626005,
    PRIEST        = 626004,
    DEATHKNIGHT   = 135771,
    SHAMAN        = 626006,
    MAGE          = 626001,
    WARLOCK       = 626007,
    MONK          = 626002,
    DRUID         = 625999,
    DEMONHUNTER   = 1260827,
    EVOKER        = 4574311,
    -- Special types
    ENEMY         = 132348,   -- Ability_Creature_Cursed_02 (skull)
    PET           = 132599,   -- Ability_Hunter_BeastCall
    NPC           = 132348,   -- Same skull icon
    UNKNOWN       = 134400,   -- INV_Misc_QuestionMark
}

-- School Colors
C.SCHOOL_COLORS = {
    [1] = { r = 1.0, g = 1.0, b = 0.0 }, -- Physical
    [2] = { r = 1.0, g = 0.9, b = 0.5 }, -- Holy
    [4] = { r = 1.0, g = 0.5, b = 0.0 }, -- Fire
    [8] = { r = 0.3, g = 1.0, b = 0.3 }, -- Nature
    [16] = { r = 0.5, g = 0.5, b = 1.0 }, -- Frost
    [32] = { r = 0.5, g = 0.0, b = 0.5 }, -- Shadow
    [64] = { r = 1.0, g = 0.5, b = 1.0 }, -- Arcane
}

-- Bar Colors based on ranking
C.BAR_COLORS = {
    { r = 1.0, g = 0.84, b = 0.0 },  -- Gold for #1
    { r = 0.75, g = 0.75, b = 0.75 }, -- Silver for #2
    { r = 0.80, g = 0.50, b = 0.20 }, -- Bronze for #3
    -- Rest will use class colors or default
}

-- Default profile
C.DEFAULT_SETTINGS = {
    profile = {
        -- General
        enabled = true,
        -- Addon language ("auto" / "enUS" / "deDE" / "esES" / "itIT" / "ruRU" / "zhCN" / "zhTW")
        -- English is the default; "auto" follows the WoW client locale, and the
        -- user picks any other language in the settings.
        language = "enUS",
        -- Settings panel theme ("light" or "dark")
        settingsTheme = "nova",

        -- Mythic+ tab — DPS calculation mode + segment behaviour.
        mythicDungeon = {
            dpsMode              = "combat",  -- "combat" or "dungeon"
            newSegmentOnBossPull = true,
            mergeTrash           = true,
            showEndPanel         = true,
            autoCloseSeconds     = 90,
        },

        -- Broadcaster Tools tab — feature toggles for streamer overlays.
        broadcaster = {
            actionTracker       = false,
            eventTracker        = false,
            arenaDpsBar         = false,
            suppressAlerts      = false,
            sixtyUpdatesPerSec  = false,
            disableMythicStuff  = false,
            disableMythicChart  = true,
            clearCacheRegularly = true,
            hideYellowHelptips  = false,
            -- Overlay frame positions (saved on drag stop)
            actionTrackerPos    = {},
            eventTrackerPos     = {},
            arenaDpsBarPos      = {},
        },
        minimap = {
            hide = false,
            minimapPos = 225,
            radius = 80,
        },
        locked = false,

        -- Start hidden: keep all windows hidden on login/reload so the player
        -- can reveal them only via the configurable key binding (feature request).
        startHidden = false,

        -- Window
        window = {
            width = 300,
            height = 200,
            scale = 1.0,
            opacity = 0.9,
            point = "CENTER",
            x = 0,
            y = 0,
            showBackground = true,
            backgroundColor = { r = 0.059, g = 0.071, b = 0.094, a = 0.95 },
            showBorder = true,
            borderColor = { r = 0.17, g = 0.2, b = 0.27, a = 1 },
            borderThickness = 1,
            rowAreaColor = { r = 0.03, g = 0.03, b = 0.04, a = 0.90 },
            showScrollbar = true,
            clickThrough = false,
            clickThroughInCombat = false,
        },

        -- Title Bar
        titleBar = {
            show = true,
            height = 24,
            color = { r = 0, g = 0, b = 0, a = 0 },
            font = C.DEFAULT_FONT_NAME,
            fontSize = 12,
            fontColor = { r = 0.93, g = 0.95, b = 0.98, a = 1 },
            accentColor = { r = 1, g = 0.42, b = 0.1, a = 1 },
            showAccentLine = false,
            buttonSize = 16,
            buttonSpacing = 2,
            autoHideButtons = false,
        },

        -- Status Bar
        statusBar = {
            show = true,
            height = 14,
            color = { r = 0.079, g = 0.091, b = 0.124, a = 0.92 },
            font = C.DEFAULT_FONT_NAME,
            fontSize = 8,
            fontColor = { r = 0.57, g = 0.576, b = 0.594, a = 1 },
        },

        -- Bars
        bars = {
            height = 22,
            spacing = 4,
            texture = "EDM Modern",
            font = C.DEFAULT_FONT_NAME,
            fontSize = 12,
            valueFontSize = 12,
            fontFlags = "",
            showRank = true,
            showPercent = true,
            showValue = true,       -- the cumulative total
            showPerSecond = true,   -- the DPS/HPS rate, toggled separately
            showColumnHeader = true, -- legend row naming the bar columns
            showIcon = true,
            highlightTopRank = true,   -- gold edge accent on the #1 bar
            pulseTopRank = true,       -- gentle pulse on that #1 accent
            zebraStripes = true,       -- alternating row background tint
            animation = true,
            animationSpeed = 0.35,
            -- Colors
            useClassColors = true,
            barColor = { r = 0.3, g = 0.3, b = 0.7, a = 1 },
            nameTextColor = { r = 0.95, g = 0.96, b = 0.99, a = 1 },
            valueTextColor = { r = 0.95, g = 0.96, b = 0.99, a = 1 },
            classColorText = true,
            -- Background
            showBarBackground = true,
            barBackgroundColor = { r = 1, g = 1, b = 1, a = 0 },
            classColorBackground = false,
            -- Border
            showBarBorder = false,
            barBorderColor = { r = 0, g = 0, b = 0, a = 0 },
            barBorderThickness = 1,
            -- Effects
            textShadow = true,
            glowOnHover = true,
            barOverlay = "none",         -- none, glossy, shadow, gradient
            -- Layout
            growDirection = "DOWN",        -- DOWN or UP
            myBarFirst = false,
            iconSize = 18,                  -- 0 = auto (bar height - 2)
            -- Advanced
            showSpecIcon = true,
            clickToDetails = true,
            rightClickMenu = true,
            flashOnCrit = true,
            showSpark = true,
            fadeInBars = true,
            barFillAlpha = 0.92,
            useClassColorBorder = false,
        },

        -- Colors
        colors = {
            useClassColors = true,
            classColorBars = true,
            classColorText = true,
            classColorBackground = false,
            selfHighlightColor = { r = 1.0, g = 1.0, b = 1.0, a = 0.15 },
            rankColors = {
                [1] = { r = 1.0, g = 0.84, b = 0.0 },   -- Gold
                [2] = { r = 0.75, g = 0.75, b = 0.75 },  -- Silver
                [3] = { r = 0.80, g = 0.50, b = 0.20 },  -- Bronze
            },
            useRankColors = false,
        },

        -- Per-skin visual effects (set by skin, can be overridden by user)
        effects = {
            overlay = "none",
            overlayColor = { r = 1, g = 1, b = 1, a = 0.08 },
            sparkColor = { r = 0.85, g = 0.9, b = 1.0 },
            sparkIntensity = 0.5,
            animSpeed = 0.35,
            animStyle = "smooth",
            flashColor = { r = 1, g = 1, b = 1 },
            hoverStyle = "subtle",
            iconShape = "square",
            valuePosition = "right",
            rankStyle = "number",
            bgStyle = "solid",
            bgDirection = "VERTICAL",
        },

        -- Tooltip
        tooltip = {
            font = C.DEFAULT_FONT_NAME,
            fontSize = 11,
            headerFontSize = 13,
            headerColor = { r = 1, g = 0.42, b = 0.1, a = 1 },
            textColor = { r = 0.95, g = 0.96, b = 0.99, a = 1 },
            valueColor = { r = 1, g = 0.536, b = 0.28, a = 1 },
            backgroundColor = { r = 0.05, g = 0.058, b = 0.078, a = 0.97 },
            borderColor = { r = 1, g = 0.42, b = 0.1, a = 1 },
            showSpellIcons = true,
            maxSpells = 30,
        },

        -- Graph
        graph = {
            enabled = EDM.useMeterAPI and false or true,
            width = EDM.useMeterAPI and 450 or 400,
            height = EDM.useMeterAPI and 220 or 200,
            lineWidth = EDM.useMeterAPI and 2.5 or 2,
            showLegend = true,
            showGrid = true,
            gridColor = { r = 0.3, g = 0.3, b = 0.3, a = 0.5 },
            updateInterval = 1,
            maxDataPoints = 300,
        },

        -- Death Recap (styled overlay over Blizzard's DeathRecapFrame)
        deathRecap = {
            enabled = true,
        },

        -- Arena Summary (scoreboard shown at PVP_MATCH_COMPLETE in arena)
        arenaSummary = {
            enabled = true,
        },

        -- Combat
        combat = {
            resetOnCombat = true,              -- Auto-start new segment on new combat (all clients)
            maxSegments = 25,
            mergePlayerPets = true,
            showOnlyBosses = false,
            minCombatTime = 3,
            combatTimeout = 3,             -- Seconds of no combat before segment ends
            keepDataMinutes = 30,          -- Keep data for 30 minutes
            persistData = true,            -- Keep segments/fights across reload & relog
            iamATank = false,              -- Force-mark yourself as tank for avoidance
                                           -- tracking. Needed on clients that have no
                                           -- assigned group roles (Classic Era, TBC),
                                           -- where roles can't be detected at all.
        },

        -- Sound cues. Only the boss outcome cues are on by default: firing on
        -- every combat start/end means a noise on every trash pull, which is
        -- why the cues exist but stay silent until switched on.
        sounds = {
            enabled = true,
            useCustomFiles = true,   -- prefer Sounds\*.ogg over built-in cues
            events = {
                combat_start = false,
                combat_end   = false,
                new_record   = false,
                reset        = false,
                boss_kill    = true,
                boss_wipe    = true,
            },
            lsm = {},                -- [event] = LibSharedMedia sound name
        },

        -- Display
        display = {
            mode = C.DISPLAY_MODE.DAMAGE_DONE,
            segment = C.SEGMENT_TYPE.CURRENT,
            numberFormat = "SHORT", -- SHORT, FULL, COMMA
            numberDecimals = 1,     -- decimals on abbreviated numbers: 0, 1 or 2
            refreshRate = 0.3,
            maxBars = 20,
            showCurrentDPS = true,         -- Show current DPS in status bar
            showDuration = true,           -- Show fight duration
            highlightSelf = true,          -- Highlight player's own bar
            useNicknames = true,           -- Show NickTag/TRP3 nicknames instead of character names
            removeRealm = true,            -- Show names without the realm (the reference's "Remove Realm Name")
            percentType = 1,               -- 1 = share of the total, 2 = relative to the top player
            colorBySchool = false,         -- Color bars by spell school instead of class
            realTimeMode = true,           -- Real-time updates vs segment-only
            autoSwitchRole = false,        -- Auto-switch mode based on role (tank=taken, healer=healing)
            flatFrame = false,             -- the rounded glass frame stays on (Epic)
            emptyState = true,             -- Show "Waiting for combat..." placeholder when no data
            useActivityTime = false,       -- DPS/HPS over per-actor active time vs segment duration (WCL)
        },

        -- Visibility (from Retail)
        visibility = {
            autoHide = false,              -- Auto-hide when leaving combat
            autoShow = false,              -- Auto-show when entering combat
            hideInCombat = false,          -- Hide when entering combat (opposite of autoHide)
            showOnlyInGroup = false,       -- Only show when in party/raid
            showOnlyInInstance = false,    -- Only show in dungeons/raids
            hideInPvP = false,             -- Hide in battlegrounds/arenas
            fadeOutOfCombat = false,       -- Fade window when out of combat
            fadeOpacity = 0.5,             -- Opacity when faded
            combatAlpha = false,           -- Use separate alpha for in-combat vs out-of-combat
            inCombatAlpha = 1.0,           -- Alpha when in combat
            outOfCombatAlpha = 0.7,        -- Alpha when out of combat
        },

        -- Advanced (merged)
        advanced = {
            debugMode = false,
            recordTargets = true,
            recordAbilities = true,
            recordTimeline = true,
        },
    },
}

-- Number Abbreviations
C.NUMBER_ABBREVIATIONS = {
    { threshold = 1e12, suffix = "T" },
    { threshold = 1e9, suffix = "B" },
    { threshold = 1e6, suffix = "M" },
    { threshold = 1e3, suffix = "K" },
}

-- Update Intervals
C.UPDATE_INTERVAL = 0.3 -- ~3 updates per second
C.GRAPH_UPDATE_INTERVAL = 1.0 -- Graph updates once per second
C.DETAIL_UPDATE_INTERVAL = 1.0 -- Detail window updates once per second

-- Max Values
C.MAX_SEGMENTS = 30
C.MAX_BARS = 50
C.MAX_GRAPH_POINTS = 600
C.MAX_DEATH_LOG_ENTRIES = 20
C.MAX_ABILITY_ENTRIES = 100

-- Make constants available
_G.EDM = EDM
