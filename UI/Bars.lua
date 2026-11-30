--[[
    EpicDamageMeter - Bars
    Bar creation, texture/font application, animation, bar pool.
]]

local ADDON_NAME, EDM = ...

EDM.Bars = {}
local Bars = EDM.Bars
local Skins = EDM.Skins
local Utils = EDM.Utils
local C = EDM.Constants
local LSM = LibStub("LibSharedMedia-3.0")
-- Animations module is loaded later in TOC but Bars functions are only called
-- at runtime (post-load), so we look it up lazily on each use.
local function Anim() return EDM.Animations end

-- Threshold below which value-change CountUp is suppressed (text snaps
-- instead of tweening). Keeps the UI calm when DPS barely changes.
local COUNTUP_MIN_DELTA = 100

-- Should we run a particular animation right now? Honors user setting
-- bars.useAnimations (default true) and the global per-anim opt-outs.
local function animEnabled(name)
    local p = EDM.db and EDM.db.profile and EDM.db.profile.bars
    if p and p.useAnimations == false then return false end
    if p and p.animOptOut and p.animOptOut[name] then return false end
    return true
end

-- Bar pool
Bars.pool = {}
Bars.active = {}
Bars.barHeight = 18
Bars.barSpacing = 1

-- Create a data bar
function Bars:CreateBar(parent, index)
    local skin = Skins:Get()
    local barSettings = skin and skin.bar or {}

    local bar = CreateFrame("Button", nil, parent, "BackdropTemplate")
    bar:SetHeight(barSettings.height or self.barHeight)
    bar:EnableMouse(true)
    -- WoW 12.0: RegisterForClicks("AnyUp") is deprecated in Retail
    if EDM.useMeterAPI then
        bar:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    else
        bar:RegisterForClicks("AnyUp")
    end

    bar.bg = bar:CreateTexture(nil, "BACKGROUND")
    bar.bg:SetAllPoints()
    bar.bg:SetColorTexture(
        barSettings.backgroundColor and barSettings.backgroundColor.r or 0.1,
        barSettings.backgroundColor and barSettings.backgroundColor.g or 0.1,
        barSettings.backgroundColor and barSettings.backgroundColor.b or 0.1,
        barSettings.backgroundColor and barSettings.backgroundColor.a or 0.6
    )

    bar.statusBar = CreateFrame("StatusBar", nil, bar)
    bar.statusBar:SetAllPoints()
    bar.statusBar:SetMinMaxValues(0, 1)
    bar.statusBar:SetValue(0)
    bar.statusBar:EnableMouse(false) -- Pass clicks through to parent button

    local texturePath = barSettings.texture or "Interface\\TargetingFrame\\UI-StatusBar"
    local texture = LSM:Fetch("statusbar", texturePath) or texturePath
    bar.statusBar:SetStatusBarTexture(texture)

    -- Spark effect (optional glow at bar edge)
    bar.spark = bar.statusBar:CreateTexture(nil, "OVERLAY")
    bar.spark:SetTexture("Interface\\AddOns\\EpicDamageMeter\\Textures\\spark_custom")
    bar.spark:SetSize(16, bar:GetHeight() * 2)
    bar.spark:SetBlendMode("ADD")
    bar.spark:SetVertexColor(1, 1, 1, 0.5)
    bar.spark:Hide()

    bar.icon = bar:CreateTexture(nil, "OVERLAY")
    bar.icon:SetSize(barSettings.iconSize or 16, barSettings.iconSize or 16)
    bar.icon:SetPoint("LEFT", bar, "LEFT", 2, 0)
    bar.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93) -- Trim icon borders

    bar.rank = bar:CreateFontString(nil, "OVERLAY")
    bar.rank:SetPoint("LEFT", bar.icon, "RIGHT", 2, 0)
    EDM_SF(bar.rank, 
        barSettings.rankFont or EDM_F(),
        barSettings.rankFontSize or 9,
        barSettings.fontFlags or "OUTLINE"
    )
    bar.rank:SetTextColor(0.8, 0.8, 0.8, 1)
    bar.rank:SetWidth(16)
    bar.rank:SetJustifyH("CENTER")

    bar.name = bar:CreateFontString(nil, "OVERLAY")
    bar.name:SetPoint("LEFT", bar.rank, "RIGHT", 2, 0)
    EDM_SF(bar.name, 
        barSettings.font or EDM_F(),
        barSettings.fontSize or 11,
        barSettings.fontFlags or "OUTLINE"
    )
    bar.name:SetTextColor(
        barSettings.fontColor and barSettings.fontColor.r or 1,
        barSettings.fontColor and barSettings.fontColor.g or 1,
        barSettings.fontColor and barSettings.fontColor.b or 1,
        barSettings.fontColor and barSettings.fontColor.a or 1
    )
    bar.name:SetJustifyH("LEFT")

    bar.value = bar:CreateFontString(nil, "OVERLAY")
    bar.value:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
    EDM_SF(bar.value, 
        barSettings.font or EDM_F(),
        barSettings.fontSize or 11,
        barSettings.fontFlags or "OUTLINE"
    )
    bar.value:SetTextColor(1, 1, 1, 1)
    bar.value:SetJustifyH("RIGHT")

    bar.percent = bar:CreateFontString(nil, "OVERLAY")
    bar.percent:SetPoint("RIGHT", bar.value, "LEFT", -4, 0)
    EDM_SF(bar.percent, 
        barSettings.font or EDM_F(),
        (barSettings.fontSize or 11) - 1,
        barSettings.fontFlags or "OUTLINE"
    )
    bar.percent:SetTextColor(0.8, 0.8, 0.8, 1)
    bar.percent:SetJustifyH("RIGHT")

    bar.name:SetPoint("RIGHT", bar.percent, "LEFT", -4, 0)

    -- Shadow (optional)
    if barSettings.showShadow then
        bar.shadow = bar:CreateTexture(nil, "BACKGROUND", nil, -1)
        bar.shadow:SetPoint("TOPLEFT", barSettings.shadowOffset or 1, -(barSettings.shadowOffset or 1))
        bar.shadow:SetPoint("BOTTOMRIGHT", barSettings.shadowOffset or 1, -(barSettings.shadowOffset or 1))
        bar.shadow:SetColorTexture(
            barSettings.shadowColor and barSettings.shadowColor.r or 0,
            barSettings.shadowColor and barSettings.shadowColor.g or 0,
            barSettings.shadowColor and barSettings.shadowColor.b or 0,
            barSettings.shadowColor and barSettings.shadowColor.a or 0.5
        )
    end

    if barSettings.glowOnHover then
        bar.glow = bar:CreateTexture(nil, "BACKGROUND", nil, -2)
        bar.glow:SetPoint("TOPLEFT", -2, 2)
        bar.glow:SetPoint("BOTTOMRIGHT", 2, -2)
        bar.glow:SetColorTexture(
            barSettings.glowColor and barSettings.glowColor.r or 1,
            barSettings.glowColor and barSettings.glowColor.g or 1,
            barSettings.glowColor and barSettings.glowColor.b or 1,
            barSettings.glowColor and barSettings.glowColor.a or 0.3
        )
        bar.glow:Hide()
    end

    bar.highlight = bar:CreateTexture(nil, "HIGHLIGHT")
    bar.highlight:SetAllPoints()
    bar.highlight:SetColorTexture(1, 1, 1, 0.1)

    bar:SetScript("OnEnter", function(self)
        if self.glow then
            self.glow:Show()
        end
        if self.actorData and EDM.Tooltip then
            EDM.Tooltip:ShowActorTooltip(self, self.actorData)
        end
    end)

    bar:SetScript("OnLeave", function(self)
        if self.glow then
            self.glow:Hide()
        end
        if EDM.Tooltip then
            EDM.Tooltip:Hide()
        end
    end)

    bar:SetScript("OnClick", function(self, button)
        if button == "LeftButton" then
            if IsShiftKeyDown() then
                -- Report
                if EDM.Combat and self.actorData then
                    print(string.format("%s: %s (%s/s)",
                        self.actorData.name,
                        Utils.FormatNumber(self.actorData.damage),
                        Utils.FormatNumber(self.actorData.damage / math.max(1, EDM.Combat:GetDuration()))
                    ))
                end
            elseif self.actorData and EDM.DetailWindow then
                EDM.DetailWindow:Show(self.actorData)
            end
        elseif button == "RightButton" then
            -- Context menu
            if EDM.Core then
                EDM.Core:CycleDisplayMode()
            end
        end
    end)

    bar.actorData = nil
    bar.targetValue = 0
    bar.currentValue = 0
    bar.index = index

    return bar
end

function Bars:GetBar(parent, index)
    if self.pool[index] then
        local bar = self.pool[index]
        bar:SetParent(parent)
        bar:Show()
        return bar
    end

    local bar = self:CreateBar(parent, index)
    self.pool[index] = bar
    return bar
end

function Bars:ReleaseBar(bar)
    bar:Hide()
    bar.actorData = nil
    -- Drop any in-flight animations so a recycled bar starts clean.
    if Anim() then
        Anim():CancelAll(bar)
        if bar.statusBar then Anim():CancelAll(bar.statusBar) end
        if bar.value then Anim():CancelAll(bar.value) end
    end
    bar._animKey = nil
    bar._lastValue = nil
    bar._lastRank = nil
    bar._shimmerActive = false
    bar._everFirst = false
    bar._peakValue = 0
end

function Bars:ReleaseAll()
    for _, bar in pairs(self.active) do
        self:ReleaseBar(bar)
    end
    wipe(self.active)
end

function Bars:SetBarData(bar, actor, rank, total, duration, mode)
    if not bar or not actor then return end

    -- Detect when the bar starts representing a different (actor, mode)
    -- pair. Animation state (peak value, last rank, shimmer flag) is
    -- per-bar but only meaningful within a single tracked entity, so we
    -- reset on switch.
    local actorKey = (actor.guid or actor.name or "?") .. "|" .. tostring(mode)
    if bar._animKey ~= actorKey then
        if Anim() then Anim():CancelAll(bar); Anim():CancelAll(bar.statusBar) end
        bar._animKey = actorKey
        bar._peakValue = 0
        bar._lastValue = nil
        bar._lastRank = nil
        bar._shimmerActive = false
        bar._everFirst = false
    end

    bar.actorData = actor

    local value = 0
    local perSecond = 0

    if mode == C.DISPLAY_MODE.DAMAGE_DONE or mode == C.DISPLAY_MODE.DPS then
        value = actor.damage or 0
        perSecond = duration > 0 and (value / duration) or 0
    elseif mode == C.DISPLAY_MODE.HEALING_DONE or mode == C.DISPLAY_MODE.HPS then
        value = actor.healing or 0
        perSecond = duration > 0 and (value / duration) or 0
    elseif mode == C.DISPLAY_MODE.DAMAGE_TAKEN then
        value = actor.damageTaken or 0
    elseif mode == C.DISPLAY_MODE.DEATHS then
        value = actor.deaths or 0
    elseif mode == C.DISPLAY_MODE.INTERRUPTS then
        value = actor.interrupts or 0
    elseif mode == C.DISPLAY_MODE.DISPELS then
        value = actor.dispels or 0
    elseif mode == C.DISPLAY_MODE.ABSORBS then
        value = actor.absorbs or 0
    elseif mode == C.DISPLAY_MODE.OVERHEALING then
        value = actor.overhealing or 0
    end

    local percent = total > 0 and (value / total) or 0
    bar.targetValue = percent

    local r, g, b = Utils.GetClassColor(actor.class)
    local barsDB = EDM.db and EDM.db.profile and EDM.db.profile.bars or {}
    local useClassColors = barsDB.useClassColors ~= false

    if useClassColors then
        bar.statusBar:SetStatusBarColor(r, g, b, 1)
    else
        -- rank colors: gold/silver/bronze, rest grey
        if rank == 1 then
            bar.statusBar:SetStatusBarColor(1, 0.84, 0, 1)
        elseif rank == 2 then
            bar.statusBar:SetStatusBarColor(0.75, 0.75, 0.75, 1)
        elseif rank == 3 then
            bar.statusBar:SetStatusBarColor(0.80, 0.50, 0.20, 1)
        else
            bar.statusBar:SetStatusBarColor(0.4, 0.4, 0.5, 1)
        end
    end

    local displayDB = EDM.db and EDM.db.profile and EDM.db.profile.display or {}
    if displayDB.highlightSelf and Utils.IsSameName(actor.name, UnitName("player")) then
        bar.bg:SetColorTexture(0.2, 0.3, 0.4, 0.8)
    else
        bar.bg:SetColorTexture(0.1, 0.1, 0.1, 0.6)
    end

    local showRank = EDM.db and EDM.db.profile.bars.showRank ~= false
    bar.rank:SetText(showRank and rank or "")
    bar.rank:SetShown(showRank)

    local coloredName = Utils.ClassColorText(actor.name, actor.class)
    bar.name:SetText(coloredName)

    local showValue = EDM.db and EDM.db.profile.bars.showValue ~= false
    local numberFormat = EDM.db and EDM.db.profile.display.numberFormat or "SHORT"
    -- The number we actually display (DPS modes show rate, others show total).
    local displayNum = (mode == C.DISPLAY_MODE.DPS or mode == C.DISPLAY_MODE.HPS)
        and perSecond or value
    local valueSuffix = (mode == C.DISPLAY_MODE.DPS or mode == C.DISPLAY_MODE.HPS)
        and "/s" or ""

    local function formatValue(n)
        return Utils.FormatNumber(n, numberFormat) .. valueSuffix
    end

    if showValue then
        local prev = bar._lastValue
        local A = Anim()
        if A and animEnabled("CountUp") and prev and prev ~= displayNum
           and math.abs(displayNum - prev) >= COUNTUP_MIN_DELTA then
            -- Tween the number for visible-but-not-spammy changes.
            A:CountUp(bar.value, prev, displayNum, {
                duration = 0.22,
                easing = "out",
                formatter = formatValue,
            })
        else
            -- Snap for tiny changes or first paint — avoids constant micro-tweens.
            bar.value:SetText(formatValue(displayNum))
        end
    else
        bar.value:SetText("")
    end
    bar.value:SetShown(showValue)
    bar._lastValue = displayNum

    local showPercent = EDM.db and EDM.db.profile.bars.showPercent ~= false
    if showPercent then
        bar.percent:SetText(Utils.FormatPercent(value, total))
    else
        bar.percent:SetText("")
    end
    bar.percent:SetShown(showPercent)

    bar.icon:SetTexture(Utils.GetClassIcon(actor.class))

    -- -----------------------------------------------------------------------
    -- Anim wiring: rank-up Glow, #1 Shimmer, first-time-#1 RecordFlash.
    -- All cheap and idempotent — won't fire repeatedly during a single rank
    -- streak because state is tracked on the bar.
    -- -----------------------------------------------------------------------
    local A = Anim()
    if A then
        local lastRank = bar._lastRank
        -- Rank improved (smaller number = higher position).
        if lastRank and rank and rank < lastRank and animEnabled("Glow") then
            local r, g, b = Utils.GetClassColor(actor.class)
            A:Glow(bar, {
                color = { r = r or 1, g = g or 0.9, b = b or 0.4 },
                duration = 0.45,
                scaleUp = 1.08,
            })
        end

        if rank == 1 then
            -- First time this bar takes #1 for this (actor, mode) — celebrate.
            if not bar._everFirst and animEnabled("RecordFlash") then
                bar._everFirst = true
                A:RecordFlash(bar, { color = { 1.0, 0.85, 0.30 }, duration = 0.7 })
            end
            -- Keep a subtle Shimmer running while #1.
            if not bar._shimmerActive and animEnabled("Shimmer") then
                bar._shimmerActive = true
                A:Shimmer(bar.statusBar, {
                    color = { 1, 0.95, 0.6, 0.30 },
                    duration = 2.2,
                })
            end
        elseif bar._shimmerActive then
            -- Dropped from #1 — stop the loop.
            A:Cancel(bar.statusBar, "Shimmer")
            bar._shimmerActive = false
        end

        -- Peak tracking for use elsewhere (tooltip / detail window).
        if value and value > (bar._peakValue or 0) then
            bar._peakValue = value
        end
    end
    bar._lastRank = rank
end

function Bars:AnimateBar(bar, instant)
    if not bar then return end

    if instant or not EDM.db or not EDM.db.profile.bars.animation then
        bar.statusBar:SetValue(bar.targetValue)
        bar.currentValue = bar.targetValue
    else
        if not bar.animating then
            bar.animating = true
            bar:SetScript("OnUpdate", function(self, elapsed)
                local diff = self.targetValue - self.currentValue
                if math.abs(diff) < 0.001 then
                    self.currentValue = self.targetValue
                    self.statusBar:SetValue(self.targetValue)
                    self.animating = false
                    self:SetScript("OnUpdate", nil)
                else
                    local speed = EDM.db.profile.bars.animationSpeed or 0.3
                    local step = diff * math.min(1, elapsed / speed)
                    self.currentValue = self.currentValue + step
                    self.statusBar:SetValue(self.currentValue)

                    -- Update spark position
                    if self.spark and self.spark:IsShown() then
                        local width = self.statusBar:GetWidth()
                        self.spark:SetPoint("CENTER", self.statusBar, "LEFT", width * self.currentValue, 0)
                    end
                end
            end)
        end
    end
end

function Bars:LayoutBars(container, bars, startIndex)
    startIndex = startIndex or 0
    local yOffset = 0
    local spacing = EDM.db and EDM.db.profile.bars.spacing or self.barSpacing
    local height = EDM.db and EDM.db.profile.bars.height or self.barHeight

    for i, bar in ipairs(bars) do
        bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT", container, "TOPLEFT", 0, -yOffset)
        bar:SetPoint("TOPRIGHT", container, "TOPRIGHT", 0, -yOffset)
        bar:SetHeight(height)
        yOffset = yOffset + height + spacing
    end

    return yOffset
end

function Bars:ApplySettings()
    local skin = Skins:Get()
    local barSettings = skin and skin.bar or {}

    -- Theme switch: cancel running anims so the freshly-themed bars
    -- repaint cleanly. The next SetBarData refresh will re-arm them.
    if Anim() then
        for _, bar in pairs(self.pool) do
            Anim():CancelAll(bar)
            if bar.statusBar then Anim():CancelAll(bar.statusBar) end
            if bar.value then Anim():CancelAll(bar.value) end
            bar._shimmerActive = false
        end
    end

    for _, bar in pairs(self.pool) do
        local texturePath = barSettings.texture or "Interface\\TargetingFrame\\UI-StatusBar"
        local texture = LSM:Fetch("statusbar", texturePath) or texturePath
        bar.statusBar:SetStatusBarTexture(texture)

        bar:SetHeight(barSettings.height or self.barHeight)

        EDM_SF(bar.name, 
            barSettings.font or EDM_F(),
            barSettings.fontSize or 11,
            barSettings.fontFlags or "OUTLINE"
        )
        EDM_SF(bar.value, 
            barSettings.font or EDM_F(),
            barSettings.fontSize or 11,
            barSettings.fontFlags or "OUTLINE"
        )
        EDM_SF(bar.percent, 
            barSettings.font or EDM_F(),
            (barSettings.fontSize or 11) - 1,
            barSettings.fontFlags or "OUTLINE"
        )
        EDM_SF(bar.rank, 
            barSettings.rankFont or EDM_F(),
            barSettings.rankFontSize or 9,
            barSettings.fontFlags or "OUTLINE"
        )

        bar.icon:SetSize(barSettings.iconSize or 16, barSettings.iconSize or 16)
    end
end
