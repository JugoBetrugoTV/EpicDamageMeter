--[[
    EpicDamageMeter – BroadcasterTools
    Streamer / broadcaster overlay widgets (Retail only):
      • Action Tracker  – scrolling cast overlay (player's spells)
      • Event Tracker   – nearby cooldowns, CC, interrupts
      • Arena DPS Bar   – team-vs-team damage comparison bar
    Controlled from the Broadcaster Tools settings tab in Config.
]]

local ADDON_NAME, EDM = ...
if not EDM.isRetail then return end   -- Retail only

EDM.BroadcasterTools = EDM.BroadcasterTools or {}
local BT = EDM.BroadcasterTools

-- Core\Utils.lua is loaded well before any UI file, so this is safe.
local Utils = EDM.Utils

local SF  = _G.EDM_SF or function() end
local SG  = _G.EDM_SG or function() end

local function L(key)
    local t = _G.EpicDamageMeter_Locale
    if t and t[key] then return t[key] end
    return key
end

local function GetProfile()
    local db = EDM.db and EDM.db.profile
    if not db then return nil end
    db.broadcaster = db.broadcaster or {}
    return db.broadcaster
end

local function FormatNumber(n)
    if EDM.Utils and EDM.Utils.FormatNumber then
        return EDM.Utils.FormatNumber(n or 0)
    end
    n = n or 0
    if n >= 1e6 then return string.format("%.1fM", n / 1e6) end
    if n >= 1e3 then return string.format("%.1fk", n / 1e3) end
    return tostring(math.floor(n))
end

local function ClassColor(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return 0.80, 0.80, 0.85
end

local FONT = "Fonts\\FRIZQT__.TTF"
local function ResolveFont()
    if EDM.Utils and EDM.Utils.GetFont then
        FONT = EDM.Utils.GetFont() or FONT
    end
end

-- ════════════════════════════════════════════════════════════════════════
--  COMMON: Draggable frame helper
-- ════════════════════════════════════════════════════════════════════════

local function MakeOverlayFrame(name, w, h, savedPos)
    local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    f:SetSize(w, h)
    f:SetFrameStrata("MEDIUM")
    f:SetFrameLevel(50)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if not self.locked then self:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        if savedPos then
            savedPos.point    = point
            savedPos.relPoint = relPoint
            savedPos.x        = x
            savedPos.y        = y
        end
    end)
    f:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    f:SetBackdropColor(0.06, 0.06, 0.10, 0.88)
    f:SetBackdropBorderColor(0.20, 0.20, 0.28, 0.70)

    -- Title bar
    f.title = f:CreateFontString(nil, "OVERLAY")
    SF(f.title, FONT, 11, "OUTLINE")
    f.title:SetPoint("TOP", 0, -4)
    f.title:SetTextColor(0.70, 0.75, 0.85, 1)

    -- Apply saved position
    if savedPos and savedPos.point then
        f:ClearAllPoints()
        f:SetPoint(savedPos.point, UIParent, savedPos.relPoint or savedPos.point,
                   savedPos.x or 0, savedPos.y or 0)
    else
        f:SetPoint("CENTER")
    end

    f:Hide()
    return f
end


-- ════════════════════════════════════════════════════════════════════════
--  1) ACTION TRACKER
--     Shows the player's spell casts as a scrolling list of bars.
--     Pattern: SENT → START/CHANNEL_START → SUCCEEDED/STOP
-- ════════════════════════════════════════════════════════════════════════

local AT = {}
BT.ActionTracker = AT

local AT_MAX_LINES      = 8
local AT_BAR_HEIGHT     = 22
local AT_BAR_SPACING    = 2
local AT_INSTANT_DECAY  = 1.2   -- seconds to show instant casts
local AT_WIDTH          = 260

-- Cast state machine
local AT_Casts     = {}   -- [castGUID] = cast info
local AT_Content   = {}   -- ordered display list, newest at [1]
local AT_LastCastId = nil -- fallback for channel castGUID (can be "" or nil)

local function AT_CreateBar(parent, index)
    local bar = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    bar:SetSize(AT_WIDTH - 8, AT_BAR_HEIGHT)
    bar:SetPoint("TOPLEFT", parent, "TOPLEFT", 4,
                 -((index - 1) * (AT_BAR_HEIGHT + AT_BAR_SPACING)) - 22)

    -- Status bar for cast progress
    bar.statusbar = CreateFrame("StatusBar", nil, bar)
    bar.statusbar:SetAllPoints()
    bar.statusbar:SetMinMaxValues(0, 100)
    bar.statusbar:SetValue(0)
    bar.statusbar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar.statusbar:SetStatusBarColor(0.40, 0.65, 1.0, 0.70)

    -- Background
    bar.bg = bar:CreateTexture(nil, "BACKGROUND")
    bar.bg:SetAllPoints()
    bar.bg:SetColorTexture(0.08, 0.08, 0.12, 0.80)

    -- Spark
    bar.spark = bar.statusbar:CreateTexture(nil, "OVERLAY")
    bar.spark:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark")
    bar.spark:SetSize(12, AT_BAR_HEIGHT + 8)
    bar.spark:SetBlendMode("ADD")
    bar.spark:SetAlpha(0.80)
    bar.spark:Hide()

    -- Spell icon (left)
    bar.icon = bar:CreateTexture(nil, "ARTWORK")
    bar.icon:SetSize(AT_BAR_HEIGHT - 2, AT_BAR_HEIGHT - 2)
    bar.icon:SetPoint("LEFT", 1, 0)
    bar.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    -- Spell name
    bar.spellName = bar:CreateFontString(nil, "OVERLAY")
    SF(bar.spellName, FONT, 10, "")
    bar.spellName:SetPoint("LEFT", bar.icon, "RIGHT", 4, 0)
    bar.spellName:SetPoint("RIGHT", bar, "RIGHT", -60, 0)
    bar.spellName:SetJustifyH("LEFT")
    bar.spellName:SetTextColor(0.95, 0.95, 0.98, 1)
    bar.spellName:SetWordWrap(false)

    -- Target name (right side)
    bar.targetName = bar:CreateFontString(nil, "OVERLAY")
    SF(bar.targetName, FONT, 9, "")
    bar.targetName:SetPoint("RIGHT", -4, 0)
    bar.targetName:SetWidth(55)
    bar.targetName:SetJustifyH("RIGHT")
    bar.targetName:SetTextColor(0.70, 0.75, 0.85, 1)
    bar.targetName:SetWordWrap(false)

    bar:Hide()
    return bar
end

-- Add a cast to the visual content list
local function AT_AddToContent(cast)
    for _, c in ipairs(AT_Content) do
        if c.id == cast.id then return end
    end
    table.insert(AT_Content, 1, cast)
    while #AT_Content > AT_MAX_LINES do
        local removed = table.remove(AT_Content)
        if removed and removed.id then AT_Casts[removed.id] = nil end
    end
end

-- Get spell icon+name via C_Spell (Retail)
local function GetSpellVisuals(spellId)
    if not spellId then return nil, "?" end
    local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(spellId)
    if info then return info.iconID, info.name end
    -- Legacy fallback
    if GetSpellInfo then
        local name, _, icon = GetSpellInfo(spellId)
        return icon, name
    end
    return nil, "?"
end

function AT:Create()
    if self.frame then return self.frame end
    ResolveFont()

    local prof = GetProfile()
    if not prof then return nil end
    prof.actionTrackerPos = prof.actionTrackerPos or {}

    local f = MakeOverlayFrame("EDM_ActionTracker", AT_WIDTH,
        22 + AT_MAX_LINES * (AT_BAR_HEIGHT + AT_BAR_SPACING) + 4,
        prof.actionTrackerPos)
    f.title:SetText(L("Action Tracker"))
    f.locked = false

    f.bars = {}
    for i = 1, AT_MAX_LINES do
        f.bars[i] = AT_CreateBar(f, i)
    end

    -- Event frame (events registered/unregistered on Enable/Disable)
    f.eventFrame = CreateFrame("Frame")

    -- OnUpdate tick for cast progress
    f:SetScript("OnUpdate", function(_, dt) AT:OnTick(dt) end)

    self.frame = f
    return f
end

function AT:RegisterEvents()
    local ef = self.frame and self.frame.eventFrame
    if not ef then return end
    ef:SetScript("OnEvent", function(_, event, ...)
        AT:OnCastEvent(event, ...)
    end)
    -- SENT has 4 args: unit, target, castGUID, spellID
    -- All others have 3 args: unit, castGUID, spellID
    Utils.SafeRegisterEvents(ef,
        "UNIT_SPELLCAST_SENT",
        "UNIT_SPELLCAST_START",
        "UNIT_SPELLCAST_SUCCEEDED",
        "UNIT_SPELLCAST_INTERRUPTED",
        "UNIT_SPELLCAST_FAILED",
        "UNIT_SPELLCAST_FAILED_QUIET",
        "UNIT_SPELLCAST_STOP",
        "UNIT_SPELLCAST_CHANNEL_START",
        "UNIT_SPELLCAST_CHANNEL_STOP")
end

function AT:OnCastEvent(event, ...)
    -- Events stay registered for the session; the flag decides whether this
    -- widget reacts. See BT:InitAll for why registration is not toggled.
    if not self._enabled then return end
    local now = GetTime()

    if event == "UNIT_SPELLCAST_SENT" then
        -- Args: unit, target, castGUID, spellID (4 args!)
        local unit, target, castGUID, spellID = ...
        if unit ~= "player" then return end
        if not castGUID or castGUID == "" then return end
        AT_Casts[castGUID] = {
            id          = castGUID,
            spellId     = spellID,
            castStart   = now,
            hasCastTime = false,
            isChannel   = false,
            success     = false,
            interrupted = false,
            done        = false,
            target      = target or "",
        }
        AT_LastCastId = castGUID

    elseif event == "UNIT_SPELLCAST_START" then
        -- Args: unit, castGUID, spellID (3 args)
        local unit, castGUID, spellID = ...
        if unit ~= "player" then return end
        local cast = castGUID and AT_Casts[castGUID]
        if cast then
            cast.hasCastTime = true
            cast.spellId = spellID or cast.spellId
            local _, _, _, startMs, endMs = UnitCastingInfo("player")
            if startMs and endMs then
                cast.castTimeStart = startMs / 1000
                cast.castTimeEnd   = endMs / 1000
            end
            AT_AddToContent(cast)
        end

    elseif event == "UNIT_SPELLCAST_CHANNEL_START" then
        local unit, castGUID, spellID = ...
        if unit ~= "player" then return end
        -- Channel castGUID can be "" or nil — fall back to last known
        if not castGUID or castGUID == "" then castGUID = AT_LastCastId end
        local cast = castGUID and AT_Casts[castGUID]
        if cast then
            cast.isChannel   = true
            cast.hasCastTime = true
            cast.spellId = spellID or cast.spellId
            local _, _, _, startMs, endMs = UnitChannelInfo("player")
            if startMs and endMs then
                cast.castTimeStart = startMs / 1000
                cast.castTimeEnd   = endMs / 1000
            end
            AT_AddToContent(cast)
        end

    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local unit, castGUID, spellID = ...
        if unit ~= "player" then return end
        local cast = castGUID and AT_Casts[castGUID]
        if cast then
            cast.success = true
            if not cast.hasCastTime then
                -- Instant cast: fabricate a 1.2s animation window
                cast.spellId       = spellID or cast.spellId
                cast.castStart     = now
                cast.castTimeStart = now
                cast.castTimeEnd   = now + AT_INSTANT_DECAY
                AT_AddToContent(cast)
            end
        end

    elseif event == "UNIT_SPELLCAST_INTERRUPTED" then
        local unit, castGUID, spellID = ...
        if unit ~= "player" then return end
        local cast = castGUID and AT_Casts[castGUID]
        if cast then
            cast.interrupted    = true
            cast.interruptTime  = now
        end

    elseif event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_FAILED_QUIET" then
        local unit, castGUID = ...
        if unit ~= "player" then return end
        local cast = castGUID and AT_Casts[castGUID]
        if cast and not cast.finished then
            cast.interrupted = true
            cast.finished    = true
            cast.finishedAt  = now
        end

    elseif event == "UNIT_SPELLCAST_STOP" then
        local unit, castGUID = ...
        if unit ~= "player" then return end
        local cast = castGUID and AT_Casts[castGUID]
        if cast and not cast.success and not cast.finished then
            -- STOP without SUCCESS = cancelled
            cast.interrupted = true
            cast.finished    = true
            cast.finishedAt  = now
        end

    elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        local unit, castGUID = ...
        if unit ~= "player" then return end
        if not castGUID or castGUID == "" then castGUID = AT_LastCastId end
        local cast = castGUID and AT_Casts[castGUID]
        if cast and not cast.finished then
            cast.success    = true
            cast.finished   = true
            cast.finishedAt = now
        end
    end
end

function AT:OnTick(dt)
    if not self.frame or not self.frame:IsShown() then return end
    local now = GetTime()

    for i = 1, AT_MAX_LINES do
        local bar  = self.frame.bars[i]
        local cast = AT_Content[i]

        if cast then
            bar:Show()

            -- Spell visuals
            local iconTex, spellName = GetSpellVisuals(cast.spellId)
            if iconTex then bar.icon:SetTexture(iconTex) end
            bar.spellName:SetText(spellName or "")
            bar.targetName:SetText(cast.target or "")

            local percent = 0
            local barW = bar:GetWidth()

            if cast.finished then
                -- ── Final state: keep bar visible with completed appearance ──
                percent = 100
                bar.spark:Hide()
                if cast.interrupted then
                    bar.statusbar:SetStatusBarColor(0.90, 0.20, 0.20, 0.55)
                elseif cast.success then
                    bar.statusbar:SetStatusBarColor(0.30, 0.85, 0.40, 0.45)
                else
                    bar.statusbar:SetStatusBarColor(0.45, 0.45, 0.50, 0.35)
                end
                -- Gentle fade: full alpha for 3s, then slowly dim
                local age = now - (cast.finishedAt or now)
                local alpha = age < 3 and 1.0 or math.max(0.40, 1.0 - (age - 3) * 0.06)
                bar:SetAlpha(alpha)

            elseif cast.hasCastTime and cast.castTimeStart and cast.castTimeEnd then
                bar:SetAlpha(1.0)
                if cast.interrupted then
                    -- Red bar, then transition to finished
                    percent = 100
                    bar.statusbar:SetStatusBarColor(0.90, 0.20, 0.20, 0.80)
                    bar.spark:Hide()
                    cast.finished   = true
                    cast.finishedAt = cast.interruptTime or now
                elseif cast.success and not cast.isChannel then
                    -- Completed cast: green, transition to finished
                    percent = 100
                    bar.statusbar:SetStatusBarColor(0.30, 0.85, 0.40, 0.70)
                    bar.spark:Hide()
                    cast.finished   = true
                    cast.finishedAt = now
                elseif cast.isChannel then
                    -- Channel: reverse progress (100 → 0)
                    local _, _, _, startMs, endMs = UnitChannelInfo("player")
                    if startMs and endMs then
                        local s = startMs / 1000
                        local e = endMs / 1000
                        local diff = e - s
                        if diff > 0 then
                            local cur = now - s
                            percent = math.abs((cur / diff) * 100 - 100)
                        end
                        bar.statusbar:SetStatusBarColor(0.55, 0.45, 1.0, 0.70)
                    else
                        -- Channel ended
                        cast.success    = true
                        cast.finished   = true
                        cast.finishedAt = now
                        percent = 100
                    end
                else
                    -- Normal cast: progress 0 → 100
                    local _, _, _, startMs, endMs = UnitCastingInfo("player")
                    if startMs and endMs then
                        local s = startMs / 1000
                        local e = endMs / 1000
                        local diff = e - s
                        if diff > 0 then
                            percent = ((now - s) / diff) * 100
                        end
                    else
                        -- Cast finished between frames
                        cast.success    = true
                        cast.finished   = true
                        cast.finishedAt = now
                        percent = 100
                    end
                    local _, class = UnitClass("player")
                    local cr, cg, cb = ClassColor(class)
                    bar.statusbar:SetStatusBarColor(cr, cg, cb, 0.65)
                end
            else
                -- Instant cast: fabricated animation bar
                bar:SetAlpha(1.0)
                local elapsed = now - cast.castStart
                percent = (elapsed / AT_INSTANT_DECAY) * 100
                if percent >= 100 then
                    percent = 100
                    cast.finished   = true
                    cast.finishedAt = now
                end
                bar.statusbar:SetStatusBarColor(0.50, 0.80, 0.50, 0.60)
            end

            percent = math.min(math.max(percent, 0), 100)
            bar.statusbar:SetValue(percent)

            -- Spark position (only during active casting)
            if not cast.finished and percent > 0 and percent < 100 then
                local sparkX = (barW / 100 * percent) - 6
                bar.spark:ClearAllPoints()
                bar.spark:SetPoint("LEFT", bar, "LEFT", sparkX, 0)
                bar.spark:Show()
            else
                bar.spark:Hide()
            end
        else
            bar:Hide()
        end
    end

    -- Purge very old entries from AT_Casts memory (60s)
    for guid, cast in pairs(AT_Casts) do
        if now - cast.castStart > 60 then AT_Casts[guid] = nil end
    end
end

function AT:Enable()
    if BT.InitAll then BT:InitAll() end
    if not self.frame then return end
    AT_Casts   = {}
    AT_Content = {}
    self._enabled = true
    self.frame:Show()
end

function AT:Disable()
    self._enabled = false
    if self.frame then self.frame:Hide() end
    AT_Casts   = {}
    AT_Content = {}
end


-- ════════════════════════════════════════════════════════════════════════
--  2) EVENT TRACKER
--     Shows nearby combat events: defensive CDs, offensive CDs,
--     crowd control, and spell interrupts.
-- ════════════════════════════════════════════════════════════════════════

local ET = {}
BT.EventTracker = ET

local ET_MAX_LINES   = 10
local ET_LINE_HEIGHT = 20
local ET_LINE_SPACE  = 1
local ET_WIDTH       = 320
local ET_DECAY       = 1.0

-- Spell type enum
local SPELLTYPE_COOLDOWN     = 1
local SPELLTYPE_OFFENSIVE    = 2
local SPELLTYPE_INTERRUPT    = 3
local SPELLTYPE_CROWDCONTROL = 4

-- Player flag bitmask
local OBJECT_TYPE_PLAYER = 0x00000400
local OBJECT_TYPE_ENEMY  = 0x00000040
local function IsPlayer(flags) return flags and bit.band(flags, OBJECT_TYPE_PLAYER) ~= 0 end
local function IsEnemy(flags)  return flags and bit.band(flags, OBJECT_TYPE_ENEMY) ~= 0 end

local ET_Events = {}

-- ── Curated spell database ──
local ET_SpellDB = {}

local defensiveCDs = {
    48707,48792,49028,55233,  -- DK
    196555,198589,209426,     -- DH
    22812,61336,102342,108238,-- Druid
    363916,370960,374348,     -- Evoker
    186265,264735,            -- Hunter
    45438,55342,113862,342245,-- Mage
    115203,116849,122278,122783, -- Monk
    498,642,1022,6940,31850,86659,204018, -- Paladin
    33206,47585,47788,64843,73325,246287, -- Priest
    1856,5277,31224,185311,   -- Rogue
    108271,198103,207399,     -- Shaman
    104773,108416,            -- Warlock
    12975,97462,118038,184364,190456,213871, -- Warrior
}
for _, id in ipairs(defensiveCDs) do ET_SpellDB[id] = { type = SPELLTYPE_COOLDOWN } end

local offensiveCDs = {
    47568,51271,63560,275699,315443, -- DK
    191427,200166,258925,     -- DH
    102560,106951,194223,323764, -- Druid
    375087,395152,            -- Evoker
    19574,193530,288613,      -- Hunter
    12472,80353,190319,365350,-- Mage
    123904,137639,152173,325197, -- Monk
    31884,105809,216331,231895,  -- Paladin
    10060,34433,194249,228260,   -- Priest
    13750,51690,79140,121471,360194, -- Rogue
    108280,114050,114051,191634, -- Shaman
    113858,113860,205180,265187, -- Warlock
    1719,107574,152277,228920,262228, -- Warrior
}
for _, id in ipairs(offensiveCDs) do ET_SpellDB[id] = { type = SPELLTYPE_OFFENSIVE } end

local ccSpells = {
    5211,6770,2094,853,118,51514,20066, -- General
    33786,99,339,78675,102359,  -- Druid
    3355,19386,187650,          -- Hunter
    82691,31661,122,157997,     -- Mage
    115078,119381,198898,       -- Monk
    10326,105421,115750,        -- Paladin
    8122,9484,64044,200196,205369,226943, -- Priest
    408,1776,1833,199804,       -- Rogue
    118905,197214,              -- Shaman
    5782,6789,30283,710,5484,   -- Warlock
    5246,132168,132169,         -- Warrior
    179057,211881,217832,       -- DH
    360806,                     -- Evoker
}
for _, id in ipairs(ccSpells) do ET_SpellDB[id] = { type = SPELLTYPE_CROWDCONTROL } end

local ET_TypeIcons = {
    [SPELLTYPE_COOLDOWN]     = "Interface\\Icons\\Spell_Holy_DevineAegis",
    [SPELLTYPE_OFFENSIVE]    = "Interface\\Icons\\Ability_DualWield",
    [SPELLTYPE_INTERRUPT]    = "Interface\\Icons\\Ability_Kick",
    [SPELLTYPE_CROWDCONTROL] = "Interface\\Icons\\Spell_Frost_FreezingBreath",
}

local ET_TypeColors = {
    [SPELLTYPE_COOLDOWN]     = {0.30, 0.70, 1.00, 0.70},
    [SPELLTYPE_OFFENSIVE]    = {1.00, 0.60, 0.20, 0.70},
    [SPELLTYPE_INTERRUPT]    = {0.90, 0.25, 0.25, 0.70},
    [SPELLTYPE_CROWDCONTROL] = {0.80, 0.40, 1.00, 0.70},
}

local function ET_CreateLine(parent, index)
    local line = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    line:SetSize(ET_WIDTH - 8, ET_LINE_HEIGHT)
    line:SetPoint("TOPLEFT", parent, "TOPLEFT", 4,
                  -((index - 1) * (ET_LINE_HEIGHT + ET_LINE_SPACE)) - 22)

    line.statusbar = CreateFrame("StatusBar", nil, line)
    line.statusbar:SetAllPoints()
    line.statusbar:SetMinMaxValues(0, 1)
    line.statusbar:SetValue(0)
    line.statusbar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    line.statusbar:SetStatusBarColor(0.40, 0.65, 1.0, 0.60)

    line.bg = line:CreateTexture(nil, "BACKGROUND")
    line.bg:SetAllPoints()
    line.bg:SetColorTexture(0.06, 0.06, 0.10, 0.75)

    line.spark = line.statusbar:CreateTexture(nil, "OVERLAY")
    line.spark:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark")
    line.spark:SetSize(10, ET_LINE_HEIGHT + 6)
    line.spark:SetBlendMode("ADD")
    line.spark:SetAlpha(0.70)
    line.spark:Hide()

    line.leftIcon = line:CreateTexture(nil, "ARTWORK")
    line.leftIcon:SetSize(ET_LINE_HEIGHT - 2, ET_LINE_HEIGHT - 2)
    line.leftIcon:SetPoint("LEFT", 1, 0)

    line.rightIcon = line:CreateTexture(nil, "ARTWORK")
    line.rightIcon:SetSize(ET_LINE_HEIGHT - 2, ET_LINE_HEIGHT - 2)
    line.rightIcon:SetPoint("RIGHT", -1, 0)
    line.rightIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    line.actionIcon = line:CreateTexture(nil, "ARTWORK")
    line.actionIcon:SetSize(14, 14)
    line.actionIcon:SetPoint("CENTER", 0, 0)
    line.actionIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    line.leftText = line:CreateFontString(nil, "OVERLAY")
    SF(line.leftText, FONT, 9, "")
    line.leftText:SetPoint("LEFT", line.leftIcon, "RIGHT", 3, 0)
    line.leftText:SetWidth((ET_WIDTH - 60) / 2 - 16)
    line.leftText:SetJustifyH("LEFT")
    line.leftText:SetTextColor(0.95, 0.95, 0.98, 1)
    line.leftText:SetWordWrap(false)

    line.rightText = line:CreateFontString(nil, "OVERLAY")
    SF(line.rightText, FONT, 9, "")
    line.rightText:SetPoint("RIGHT", line.rightIcon, "LEFT", -3, 0)
    line.rightText:SetWidth((ET_WIDTH - 60) / 2 - 16)
    line.rightText:SetJustifyH("RIGHT")
    line.rightText:SetTextColor(0.90, 0.90, 0.95, 1)
    line.rightText:SetWordWrap(false)

    -- Each line has its own OnUpdate for the 1-second fill animation
    line.gameTime = 0
    line:SetScript("OnUpdate", function(self)
        local elapsed = GetTime() - self.gameTime
        local pct = math.min(elapsed, ET_DECAY) / ET_DECAY
        self.statusbar:SetValue(pct)
        if pct < 1 then
            local w = self:GetWidth()
            self.spark:ClearAllPoints()
            self.spark:SetPoint("LEFT", self, "LEFT", w * pct - 5, 0)
            self.spark:Show()
        else
            self.spark:Hide()
        end
    end)

    line:Hide()
    return line
end

function ET:Create()
    if self.frame then return self.frame end
    ResolveFont()

    local prof = GetProfile()
    if not prof then return nil end
    prof.eventTrackerPos = prof.eventTrackerPos or {}

    local f = MakeOverlayFrame("EDM_EventTracker", ET_WIDTH,
        22 + ET_MAX_LINES * (ET_LINE_HEIGHT + ET_LINE_SPACE) + 4,
        prof.eventTrackerPos)
    f.title:SetText(L("Event Tracker"))
    f.locked = false

    f.lines = {}
    for i = 1, ET_MAX_LINES do
        f.lines[i] = ET_CreateLine(f, i)
    end

    -- CLEU frame (events registered/unregistered on Enable/Disable)
    f.eventFrame = CreateFrame("Frame")

    self.frame = f
    return f
end

function ET:RegisterEvents()
    local ef = self.frame and self.frame.eventFrame
    if not ef then return end
    -- CLEU only exists for addons below 12.0. Asking for it on Midnight is a
    -- protected call the client refuses outright.
    if not EDM.hasCombatLog then return end
    Utils.SafeRegisterEvents(ef, "COMBAT_LOG_EVENT_UNFILTERED")
    ef:SetScript("OnEvent", function() ET:OnCLEU() end)
end

function ET:OnCLEU()
    if not self._enabled then return end
    local timestamp, token, hideCaster, sourceGUID, sourceName, sourceFlags,
          sourceRaidFlags, destGUID, destName, destFlags, destRaidFlags,
          spellId, spellName, spellSchool, extraSpellId, extraSpellName
          = CombatLogGetCurrentEventInfo()

    if not sourceFlags or not IsPlayer(sourceFlags) then return end

    local eventType = nil
    local displaySpellName = spellName or ""
    local displayTarget = destName or ""

    if token == "SPELL_INTERRUPT" then
        eventType = SPELLTYPE_INTERRUPT
        displaySpellName = extraSpellName or spellName or ""
        displayTarget = destName or ""
    elseif token == "SPELL_CAST_SUCCESS" then
        local db = ET_SpellDB[spellId]
        if db then eventType = db.type end
    elseif token == "SPELL_AURA_APPLIED" then
        local db = ET_SpellDB[spellId]
        if db and db.type == SPELLTYPE_CROWDCONTROL then
            eventType = SPELLTYPE_CROWDCONTROL
        end
    end

    if not eventType then return end

    local entry = {
        eventType      = eventType,
        spellId        = spellId,
        spellName      = displaySpellName,
        sourceName     = sourceName or "???",
        sourceGUID     = sourceGUID,
        isEnemy        = IsEnemy(sourceFlags),
        targetName     = displayTarget,
        extraSpellId   = extraSpellId,
        gameTime       = GetTime(),
    }

    table.insert(ET_Events, 1, entry)
    while #ET_Events > ET_MAX_LINES do table.remove(ET_Events) end

    -- Refresh visible lines
    self:RefreshLines()
end

function ET:RefreshLines()
    if not self.frame or not self.frame:IsShown() then return end

    for i = 1, ET_MAX_LINES do
        local line = self.frame.lines[i]
        local evt  = ET_Events[i]

        if evt then
            line:Show()

            -- Caster class icon
            local _, class = GetPlayerInfoByGUID(evt.sourceGUID)
            if class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class] then
                line.leftIcon:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES")
                local c = CLASS_ICON_TCOORDS[class]
                line.leftIcon:SetTexCoord(c[1], c[2], c[3], c[4])
            else
                line.leftIcon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
                line.leftIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            end

            -- Caster name with class color
            local cR, cG, cB = ClassColor(class)
            if evt.isEnemy then
                line.leftText:SetText("|cffff4444" .. evt.sourceName .. "|r")
                line.bg:SetColorTexture(0.20, 0.06, 0.06, 0.75)
            else
                line.leftText:SetText(string.format("|cff%02x%02x%02x%s|r",
                    cR * 255, cG * 255, cB * 255, evt.sourceName))
                line.bg:SetColorTexture(0.06, 0.06, 0.10, 0.75)
            end

            -- Action type icon (center)
            local typeIcon = ET_TypeIcons[evt.eventType]
            if typeIcon then
                line.actionIcon:SetTexture(typeIcon)
                line.actionIcon:Show()
            else
                line.actionIcon:Hide()
            end

            -- Right side: spell icon + text
            local spellIcon
            if evt.eventType == SPELLTYPE_INTERRUPT and evt.extraSpellId then
                spellIcon = select(1, GetSpellVisuals(evt.extraSpellId))
                line.rightText:SetText(evt.spellName)
            else
                spellIcon = select(1, GetSpellVisuals(evt.spellId))
                if evt.eventType == SPELLTYPE_COOLDOWN or evt.eventType == SPELLTYPE_CROWDCONTROL then
                    line.rightText:SetText(evt.targetName)
                else
                    line.rightText:SetText(evt.spellName)
                end
            end
            if spellIcon then line.rightIcon:SetTexture(spellIcon) end

            -- Status bar color
            local col = ET_TypeColors[evt.eventType] or {0.40, 0.65, 1.0, 0.60}
            line.statusbar:SetStatusBarColor(col[1], col[2], col[3], col[4])

            -- Set animation start time (lineOnTick reads this)
            line.gameTime = evt.gameTime
        else
            line:Hide()
        end
    end
end

function ET:Enable()
    if BT.InitAll then BT:InitAll() end
    if not self.frame then return end
    ET_Events = {}
    self._enabled = true
    self.frame:Show()
end

function ET:Disable()
    self._enabled = false
    if self.frame then self.frame:Hide() end
    ET_Events = {}
end


-- ════════════════════════════════════════════════════════════════════════
--  3) ARENA DPS BAR
--     Split bar showing team damage. 5-second rolling window via CLEU.
-- ════════════════════════════════════════════════════════════════════════

local AB = {}
BT.ArenaDpsBar = AB

local AB_WIDTH       = 400
local AB_HEIGHT      = 50
local AB_BAR_HEIGHT  = 24
local AB_TICK_RATE   = 0.10
local AB_SAMPLE_SIZE = 5
local AB_MAX_BUFFER  = math.floor(AB_SAMPLE_SIZE / AB_TICK_RATE)

-- CLEU-based damage accumulation
local AB_GreenTotal  = 0   -- player team total damage this segment
local AB_YellowTotal = 0   -- enemy team total damage this segment

-- Rolling buffers
local AB_GreenBuf  = { samples = {}, total = 0, lastSnap = 0 }
local AB_YellowBuf = { samples = {}, total = 0, lastSnap = 0 }

-- Arena team assignment from C_PvP
local AB_PlayerTeam = 0  -- 0 = green, 1 = yellow (swapped if needed)
local AB_FriendlyGUIDs = {}

local function AB_ResetAll()
    AB_GreenTotal  = 0
    AB_YellowTotal = 0
    AB_GreenBuf  = { samples = {}, total = 0, lastSnap = 0 }
    AB_YellowBuf = { samples = {}, total = 0, lastSnap = 0 }
    AB_FriendlyGUIDs = {}
end

local function AB_BuildRoster()
    AB_FriendlyGUIDs = {}
    -- Player is always friendly
    AB_FriendlyGUIDs[UnitGUID("player")] = true
    -- Group members
    local prefix = IsInRaid() and "raid" or "party"
    local count  = IsInRaid() and GetNumGroupMembers() or GetNumGroupMembers() - 1
    for i = 1, count do
        local guid = UnitGUID(prefix .. i)
        if guid then AB_FriendlyGUIDs[guid] = true end
    end
end

local function AB_CreateSplitBar(parent)
    local bar = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    bar:SetSize(AB_WIDTH - 16, AB_BAR_HEIGHT)
    bar:SetPoint("CENTER", parent, "CENTER", 0, -4)

    bar.bg = bar:CreateTexture(nil, "BACKGROUND")
    bar.bg:SetAllPoints()
    bar.bg:SetColorTexture(0.10, 0.10, 0.14, 0.90)

    bar.greenBar = bar:CreateTexture(nil, "ARTWORK")
    bar.greenBar:SetPoint("TOPLEFT")
    bar.greenBar:SetPoint("BOTTOMLEFT")
    bar.greenBar:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar.greenBar:SetVertexColor(0.30, 0.85, 0.40, 0.85)

    bar.yellowBar = bar:CreateTexture(nil, "ARTWORK")
    bar.yellowBar:SetPoint("TOPRIGHT")
    bar.yellowBar:SetPoint("BOTTOMRIGHT")
    bar.yellowBar:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar.yellowBar:SetVertexColor(0.95, 0.75, 0.20, 0.85)

    bar.spark = bar:CreateTexture(nil, "OVERLAY")
    bar.spark:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark")
    bar.spark:SetSize(16, AB_BAR_HEIGHT + 12)
    bar.spark:SetBlendMode("ADD")
    bar.spark:SetPoint("CENTER")

    bar.greenLabel = bar:CreateFontString(nil, "OVERLAY")
    SF(bar.greenLabel, FONT, 12, "OUTLINE")
    bar.greenLabel:SetPoint("LEFT", 6, 0)
    bar.greenLabel:SetTextColor(0.30, 1.00, 0.45, 1)
    bar.greenLabel:SetText("0")

    bar.yellowLabel = bar:CreateFontString(nil, "OVERLAY")
    SF(bar.yellowLabel, FONT, 12, "OUTLINE")
    bar.yellowLabel:SetPoint("RIGHT", -6, 0)
    bar.yellowLabel:SetTextColor(1.00, 0.85, 0.30, 1)
    bar.yellowLabel:SetText("0")

    -- Set initial widths
    local w = bar:GetWidth()
    bar.greenBar:SetWidth(w * 0.5)
    bar.yellowBar:SetWidth(w * 0.5)

    return bar
end

function AB:Create()
    if self.frame then return self.frame end
    ResolveFont()

    local prof = GetProfile()
    if not prof then return nil end
    prof.arenaDpsBarPos = prof.arenaDpsBarPos or {}

    local f = MakeOverlayFrame("EDM_ArenaDpsBar", AB_WIDTH, AB_HEIGHT,
        prof.arenaDpsBarPos)
    f.title:SetText(L("Arena DPS Bar"))
    f.locked = false
    f.splitBar = AB_CreateSplitBar(f)
    f.tickAccum   = 0
    f.screenAccum = 0
    f.active      = false

    -- CLEU + zone events (registered/unregistered on Enable/Disable)
    f.eventFrame = CreateFrame("Frame")

    -- OnUpdate for sampling
    f:SetScript("OnUpdate", function(_, dt) AB:OnTick(dt) end)

    self.frame = f
    return f
end

function AB:RegisterEvents()
    local ef = self.frame and self.frame.eventFrame
    if not ef then return end
    -- Same gate as the Event Tracker: CLEU is refused outright on 12.0+, the
    -- zone/roster events are fine everywhere.
    if EDM.hasCombatLog then
        Utils.SafeRegisterEvents(ef, "COMBAT_LOG_EVENT_UNFILTERED")
    end
    Utils.SafeRegisterEvents(ef,
        "ZONE_CHANGED_NEW_AREA",
        "PLAYER_ENTERING_WORLD",
        "GROUP_ROSTER_UPDATE")
    ef:SetScript("OnEvent", function(_, event)
        if not AB._enabled then return end
        if event == "COMBAT_LOG_EVENT_UNFILTERED" then
            AB:OnCLEU()
        else
            AB:CheckZone()
            AB_BuildRoster()
        end
    end)
end


function AB:OnCLEU()
    local _, token, _, sourceGUID, _, sourceFlags, _, _, _, _, _,
          amount = CombatLogGetCurrentEventInfo()

    -- Only damage events
    if not token then return end
    local isDmg = token == "SWING_DAMAGE" or token == "SPELL_DAMAGE"
                  or token == "SPELL_PERIODIC_DAMAGE" or token == "RANGE_DAMAGE"
    if not isDmg then return end
    if not sourceGUID then return end

    -- Extract amount based on token
    local dmg = 0
    if token == "SWING_DAMAGE" then
        -- Swing: amount is arg 12
        dmg = select(12, CombatLogGetCurrentEventInfo()) or 0
    else
        -- Spell/range: amount is arg 15
        dmg = select(15, CombatLogGetCurrentEventInfo()) or 0
    end
    dmg = tonumber(tostring(dmg)) or 0

    if AB_FriendlyGUIDs[sourceGUID] then
        AB_GreenTotal = AB_GreenTotal + dmg
    elseif IsPlayer(sourceFlags) then
        AB_YellowTotal = AB_YellowTotal + dmg
    end
end

function AB:CheckZone()
    if not self.frame then return end
    local prof = GetProfile()
    if not prof or not prof.arenaDpsBar then
        self.frame.active = false
        return
    end
    local _, instanceType = IsInInstance()
    if instanceType == "arena" then
        self.frame.active = true
        AB_ResetAll()
        AB_BuildRoster()
    else
        self.frame.active = false
    end
end

function AB:OnTick(dt)
    if not self.frame or not self.frame:IsShown() then return end
    if not self.frame.active then return end

    self.frame.tickAccum = self.frame.tickAccum + dt
    if self.frame.tickAccum < AB_TICK_RATE then return end
    self.frame.tickAccum = self.frame.tickAccum - AB_TICK_RATE

    -- Sample delta for green team
    local greenDelta = AB_GreenTotal - AB_GreenBuf.lastSnap
    if greenDelta < 0 then greenDelta = 0 end
    AB_GreenBuf.lastSnap = AB_GreenTotal
    table.insert(AB_GreenBuf.samples, 1, greenDelta)
    AB_GreenBuf.total = AB_GreenBuf.total + greenDelta
    if #AB_GreenBuf.samples > AB_MAX_BUFFER then
        local old = table.remove(AB_GreenBuf.samples)
        AB_GreenBuf.total = AB_GreenBuf.total - (old or 0)
    end

    -- Sample delta for yellow team
    local yellowDelta = AB_YellowTotal - AB_YellowBuf.lastSnap
    if yellowDelta < 0 then yellowDelta = 0 end
    AB_YellowBuf.lastSnap = AB_YellowTotal
    table.insert(AB_YellowBuf.samples, 1, yellowDelta)
    AB_YellowBuf.total = AB_YellowBuf.total + yellowDelta
    if #AB_YellowBuf.samples > AB_MAX_BUFFER then
        local old = table.remove(AB_YellowBuf.samples)
        AB_YellowBuf.total = AB_YellowBuf.total - (old or 0)
    end

    -- DPS
    local greenDps  = AB_GreenBuf.total / AB_SAMPLE_SIZE
    local yellowDps = AB_YellowBuf.total / AB_SAMPLE_SIZE
    local totalDps  = greenDps + yellowDps

    -- Update split bar
    local bar = self.frame.splitBar
    if not bar then return end
    local barW = bar:GetWidth()
    local pct = totalDps > 0 and (greenDps / totalDps) or 0.5

    bar.greenBar:SetWidth(math.max(barW * pct, 1))
    bar.yellowBar:SetWidth(math.max(barW * (1 - pct), 1))

    bar.spark:ClearAllPoints()
    bar.spark:SetPoint("CENTER", bar, "LEFT", barW * pct, 0)

    -- Screen labels (throttled to 4Hz)
    self.frame.screenAccum = self.frame.screenAccum + AB_TICK_RATE
    if self.frame.screenAccum >= 0.25 then
        self.frame.screenAccum = 0
        bar.greenLabel:SetText(FormatNumber(greenDps))
        bar.yellowLabel:SetText(FormatNumber(yellowDps))
    end
end

function AB:Enable()
    if BT.InitAll then BT:InitAll() end
    if not self.frame then return end
    AB_ResetAll()
    self._enabled = true
    self.frame:Show()
    self:CheckZone()
end

function AB:Disable()
    self._enabled = false
    if self.frame then
        self.frame:Hide()
        self.frame.active = false
    end
    AB_ResetAll()
end


-- ════════════════════════════════════════════════════════════════════════
--  OPTIONS PANELS
--  Each tracker gets a popup options frame (like the reference's options panels)
-- ════════════════════════════════════════════════════════════════════════

local function MakeOptionsPanel(name, title, width, height)
    local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    f:SetSize(width, height)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(200)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14,
        insets   = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    f:SetBackdropColor(0.08, 0.08, 0.12, 0.95)
    f:SetBackdropBorderColor(0.35, 0.35, 0.45, 0.80)

    -- Title
    local t = f:CreateFontString(nil, "OVERLAY")
    SF(t, FONT, 12, "OUTLINE")
    t:SetPoint("TOP", 0, -8)
    t:SetTextColor(1, 0.82, 0, 1)
    t:SetText(title)
    f.titleText = t

    -- Close button
    local cb = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    cb:SetPoint("TOPRIGHT", -2, -2)

    -- ESC to close
    tinsert(UISpecialFrames, name)

    f:Hide()
    return f
end

-- Helper: create a labeled checkbox row
local function OptCheckbox(parent, x, y, label, getValue, setValue)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", x, y)
    cb:SetSize(24, 24)
    cb:SetChecked(getValue())
    cb:SetScript("OnClick", function(self) setValue(self:GetChecked()) end)
    local text = cb:CreateFontString(nil, "OVERLAY")
    SF(text, FONT, 10, "")
    text:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    text:SetTextColor(0.90, 0.90, 0.95, 1)
    text:SetText(L(label))
    return cb
end

-- Helper: create a labeled slider row
local function OptSlider(parent, x, y, label, minVal, maxVal, step, getValue, setValue)
    local lbl = parent:CreateFontString(nil, "OVERLAY")
    SF(lbl, FONT, 10, "")
    lbl:SetPoint("TOPLEFT", x, y)
    lbl:SetTextColor(0.85, 0.85, 0.90, 1)
    lbl:SetText(L(label))

    local sl = CreateFrame("Slider", nil, parent, "OptionsSliderTemplate")
    sl:SetPoint("TOPLEFT", x + 120, y - 2)
    sl:SetSize(140, 16)
    sl:SetMinMaxValues(minVal, maxVal)
    sl:SetValueStep(step)
    sl:SetObeyStepOnDrag(true)
    sl:SetValue(getValue())
    sl.Low:SetText(minVal)
    sl.High:SetText(maxVal)

    local valText = parent:CreateFontString(nil, "OVERLAY")
    SF(valText, FONT, 10, "")
    valText:SetPoint("LEFT", sl, "RIGHT", 6, 0)
    valText:SetTextColor(0.70, 0.75, 0.85, 1)
    valText:SetText(getValue())

    sl:SetScript("OnValueChanged", function(self, val)
        val = math.floor(val / step + 0.5) * step
        setValue(val)
        valText:SetText(val)
    end)
    return sl
end

-- Section header
local function OptHeader(parent, x, y, text)
    local h = parent:CreateFontString(nil, "OVERLAY")
    SF(h, FONT, 11, "")
    h:SetPoint("TOPLEFT", x, y)
    h:SetTextColor(1, 0.82, 0, 1)
    h:SetText(L(text))
    return h
end

-- ── Action Tracker Options ──
function BT:OpenActionTrackerOptions()
    if self._atOpts then self._atOpts:Show(); return end
    ResolveFont()
    local f = MakeOptionsPanel("EDM_ATOptions", "EpicDamageMeter: Action Tracker", 440, 280)
    self._atOpts = f

    local prof = GetProfile() or {}
    prof.atOpts = prof.atOpts or { locked = false, barHeight = 22, barSpace = 2,
        width = 260, showSpark = true, scale = 1.0 }
    local o = prof.atOpts

    OptHeader(f, 14, -30, "Frame Settings:")
    OptCheckbox(f, 14, -52, "Locked", function() return o.locked end, function(v)
        o.locked = v
        if AT.frame then AT.frame.locked = v end
    end)
    OptCheckbox(f, 14, -78, "Show Spark", function() return o.showSpark ~= false end, function(v)
        o.showSpark = v
    end)

    OptHeader(f, 230, -30, "Bar Settings:")
    OptSlider(f, 14, -110, "Bar Height:", 14, 40, 1,
        function() return o.barHeight or 22 end,
        function(v) o.barHeight = v end)
    OptSlider(f, 14, -140, "Bar Space:", 0, 10, 1,
        function() return o.barSpace or 2 end,
        function(v) o.barSpace = v end)
    OptSlider(f, 14, -170, "Window Width:", 150, 500, 10,
        function() return o.width or 260 end,
        function(v) o.width = v; if AT.frame then AT.frame:SetWidth(v) end end)
    OptSlider(f, 14, -200, "Scale:", 0.5, 2.0, 0.05,
        function() return o.scale or 1.0 end,
        function(v) o.scale = v; if AT.frame then AT.frame:SetScale(v) end end)

    f:Show()
end

-- ── Event Tracker Options ──
function BT:OpenEventTrackerOptions()
    if self._etOpts then self._etOpts:Show(); return end
    ResolveFont()
    local f = MakeOptionsPanel("EDM_ETOptions", "EpicDamageMeter: Event Tracker Options", 500, 300)
    self._etOpts = f

    local prof = GetProfile() or {}
    prof.etOpts = prof.etOpts or { locked = false, showTitle = true, lineHeight = 20,
        fontSize = 9, showCCPvP = true, showCCPvE = false, anonymize = false,
        anonymizeSelf = false }
    local o = prof.etOpts

    OptHeader(f, 14, -30, "Frame Settings:")
    OptCheckbox(f, 14, -52, "Enabled", function() return (GetProfile() or {}).eventTracker end, function(v)
        local p = GetProfile()
        if p then p.eventTracker = v end
        if v then ET:Enable() else ET:Disable() end
    end)
    OptCheckbox(f, 14, -78, "Locked", function() return o.locked end, function(v)
        o.locked = v
        if ET.frame then ET.frame.locked = v end
    end)
    OptCheckbox(f, 14, -104, "Show Title", function() return o.showTitle ~= false end, function(v)
        o.showTitle = v
        if ET.frame and ET.frame.title then ET.frame.title:SetShown(v) end
    end)

    OptHeader(f, 260, -30, "Line Settings:")
    OptSlider(f, 14, -140, "Line Height:", 12, 32, 1,
        function() return o.lineHeight or 20 end,
        function(v) o.lineHeight = v end)
    OptSlider(f, 14, -170, "Font Size:", 7, 14, 1,
        function() return o.fontSize or 9 end,
        function(v) o.fontSize = v end)

    OptCheckbox(f, 14, -200, "Show Crowd Control in PvP zone", function() return o.showCCPvP ~= false end,
        function(v) o.showCCPvP = v end)
    OptCheckbox(f, 14, -226, "Show Crowd Control in PvE zone", function() return o.showCCPvE end,
        function(v) o.showCCPvE = v end)
    OptCheckbox(f, 14, -252, "Anonymize Player Names", function() return o.anonymize end,
        function(v) o.anonymize = v end)

    f:Show()
end

-- ── Arena DPS Bar Options ──
function BT:OpenArenaDpsBarOptions()
    if self._abOpts then self._abOpts:Show(); return end
    ResolveFont()
    local f = MakeOptionsPanel("EDM_ABOptions", "EpicDamageMeter: Arena Damage Bar Options", 460, 280)
    self._abOpts = f

    local prof = GetProfile() or {}
    prof.abOpts = prof.abOpts or { locked = true, showTitle = true, width = 400,
        height = 24, fontSize = 12, sampleSize = 5, scale = 1.0 }
    local o = prof.abOpts

    OptHeader(f, 14, -30, "Frame Settings:")
    OptCheckbox(f, 14, -52, "Enabled", function() return (GetProfile() or {}).arenaDpsBar end, function(v)
        local p = GetProfile()
        if p then p.arenaDpsBar = v end
        if v then AB:Enable() else AB:Disable() end
    end)
    OptCheckbox(f, 14, -78, "Locked", function() return o.locked end, function(v)
        o.locked = v
        if AB.frame then AB.frame.locked = v end
    end)
    OptCheckbox(f, 14, -104, "Show Title", function() return o.showTitle ~= false end, function(v)
        o.showTitle = v
        if AB.frame and AB.frame.title then AB.frame.title:SetShown(v) end
    end)

    OptHeader(f, 260, -30, "Text Settings:")
    OptSlider(f, 14, -140, "Font Size:", 8, 24, 1,
        function() return o.fontSize or 12 end,
        function(v) o.fontSize = v end)
    OptSlider(f, 14, -170, "Speed (seconds):", 1, 10, 1,
        function() return o.sampleSize or 5 end,
        function(v) o.sampleSize = v end)
    OptSlider(f, 14, -200, "Width:", 200, 600, 10,
        function() return o.width or 400 end,
        function(v) o.width = v; if AB.frame then AB.frame:SetWidth(v) end end)
    OptSlider(f, 14, -230, "Height:", 16, 40, 1,
        function() return o.height or 24 end,
        function(v) o.height = v end)

    f:Show()
end


-- ════════════════════════════════════════════════════════════════════════
--  MASTER TOGGLE
-- ════════════════════════════════════════════════════════════════════════

-- Build all three widgets and register their events ONCE, at login.
--
-- Registering lazily from Enable() was the cause of the
-- ADDON_ACTION_FORBIDDEN reports: flipping a checkbox inside an arena ran
-- RegisterEvent while the client had addon actions restricted. Wrapping the
-- call in pcall did not help — the block happens below Lua, so the client
-- raises the forbidden event whether or not we catch a Lua error.
--
-- The reference meter never hits this because it registers everything at
-- file scope on load and lets the handlers decide whether to act. Same here
-- now: registration happens once, Enable/Disable only flip a flag and show
-- or hide the frame, and each handler returns early while disabled.
function BT:InitAll()
    for _, mod in ipairs({ AT, ET, AB }) do
        if not mod._eventsReady then
            if not mod.frame and mod.Create then pcall(mod.Create, mod) end
            if mod.frame and mod.RegisterEvents then
                pcall(mod.RegisterEvents, mod)
                mod._eventsReady = true
            end
            if mod.frame then mod.frame:Hide() end
        end
    end
end

function BT:LoadAll()
    local prof = GetProfile()
    if not prof then return end
    self:InitAll()
    if prof.actionTracker then AT:Enable() else AT:Disable() end
    if prof.eventTracker  then ET:Enable() else ET:Disable() end
    if prof.arenaDpsBar   then AB:Enable() else AB:Disable() end
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    C_Timer.After(1, function() BT:LoadAll() end)
end)
