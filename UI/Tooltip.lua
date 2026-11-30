--[[
    EpicDamageMeter - Tooltip
    Custom per-actor and per-ability tooltip frame, pooled line FontStrings.
]]

local ADDON_NAME, EDM = ...

EDM.Tooltip = {}
local Tooltip = EDM.Tooltip
local Skins = EDM.Skins
local Utils = EDM.Utils
local C = EDM.Constants

local function L(key)
    local t = _G.EpicDamageMeter_Locale
    if t and t[key] then return t[key] end
    return key
end

Tooltip.frame = nil

function Tooltip:Initialize()
    if self.frame then return end

    local skin = Skins:Get()
    local tooltipSettings = skin and skin.tooltip or {}

    self.frame = CreateFrame("Frame", "EDMTooltip", UIParent, "BackdropTemplate")
    self.frame:SetFrameStrata("TOOLTIP")
    self.frame:SetFrameLevel(100)
    self.frame:SetClampedToScreen(true)

    self.frame:SetBackdrop({
        bgFile = tooltipSettings.background or "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 }
    })
    self.frame:SetBackdropColor(
        tooltipSettings.backgroundColor and tooltipSettings.backgroundColor.r or 0.05,
        tooltipSettings.backgroundColor and tooltipSettings.backgroundColor.g or 0.05,
        tooltipSettings.backgroundColor and tooltipSettings.backgroundColor.b or 0.08,
        tooltipSettings.backgroundColor and tooltipSettings.backgroundColor.a or 0.95
    )
    self.frame:SetBackdropBorderColor(
        tooltipSettings.borderColor and tooltipSettings.borderColor.r or 0.3,
        tooltipSettings.borderColor and tooltipSettings.borderColor.g or 0.3,
        tooltipSettings.borderColor and tooltipSettings.borderColor.b or 0.4,
        tooltipSettings.borderColor and tooltipSettings.borderColor.a or 1
    )

    self.lines = {}
    self.headerFont = tooltipSettings.headerFont or EDM_F()
    self.headerFontSize = tooltipSettings.headerFontSize or 13
    self.font = tooltipSettings.font or EDM_F()
    self.fontSize = tooltipSettings.fontSize or 11
    self.padding = tooltipSettings.padding or 10

    self.frame:Hide()
end

function Tooltip:GetLine(index, isHeader)
    if self.lines[index] then
        self.lines[index]:Show()
        return self.lines[index]
    end

    local line = self.frame:CreateFontString(nil, "OVERLAY")
    EDM_SF(line,
        isHeader and self.headerFont or self.font,
        isHeader and self.headerFontSize or self.fontSize,
        isHeader and "OUTLINE" or ""
    )
    line:SetJustifyH("LEFT")

    self.lines[index] = line
    return line
end

function Tooltip:AddLine(text, r, g, b, isHeader)
    local index = #self.lines + 1
    local line = self:GetLine(index, isHeader)

    line:SetText(text)
    line:SetTextColor(r or 1, g or 1, b or 1, 1)

    return line
end

function Tooltip:Clear()
    for _, line in ipairs(self.lines) do
        line:Hide()
        line:SetText("")
    end
    wipe(self.lines)
end

-- Live C_DamageMeter lookup for a single source GUID across multiple
-- session enums. On Retail during combat, the database actor stubs are
-- zero-initialised (bars get their width directly from session.totalAmount,
-- not from the actor record). Without this lookup the tooltip would show
-- 0/0/0 mid-fight and only fill in after PLAYER_REGEN_ENABLED imports the
-- final session totals back into the database actor.
local function fetchLiveSourceStats(actor, sessionType)
    if not (EDM.useMeterAPI and C_DamageMeter and C_DamageMeter.GetCombatSessionFromType) then
        return nil
    end
    local Enum = _G.Enum
    local DST = Enum and Enum.DamageMeterSessionType or {}
    local DMT = Enum and Enum.DamageMeterType or {}
    sessionType = sessionType or (DST.Current or 1)

    local targetGUID = actor.guid
    local targetName = actor.name
    local playerGUID = UnitGUID("player")

    -- pcalled equality: comparing two SecretValues can taint the caller.
    local function safeEq(a, b)
        local ok, eq = pcall(function() return a == b end)
        return ok and eq
    end

    local function find(enumType)
        if enumType == nil then return nil, nil end
        local ok, session = pcall(C_DamageMeter.GetCombatSessionFromType, sessionType, enumType)
        if not ok or not session or not session.combatSources then return nil, nil end
        for _, s in ipairs(session.combatSources) do
            -- Match priority: local player (NeverSecret bool), then GUID
            -- if neither is SecretValue, finally fall back to name.
            local match = false
            if s.isLocalPlayer and targetGUID and safeEq(targetGUID, playerGUID) then
                match = true
            elseif targetGUID and not (issecretvalue and (issecretvalue(targetGUID) or issecretvalue(s.sourceGUID))) then
                if safeEq(s.sourceGUID, targetGUID) then match = true end
            end
            if not match and targetName and not (issecretvalue and issecretvalue(s.name)) then
                if safeEq(s.name, targetName) then match = true end
            end
            if match then return s, session end
        end
        return nil, nil
    end

    local res = {}
    local dmgSrc,  dmgSess  = find(DMT.DamageDone or 0)
    local healSrc, healSess = find(DMT.HealingDone or 2)
    local absSrc            = find(DMT.Absorbs or 4)
    local intSrc            = find(DMT.Interrupts or 5)
    local disSrc            = find(DMT.Dispels or 6)
    local dtSrc             = find(DMT.DamageTaken)

    res.duration = (dmgSess and dmgSess.durationSeconds)
                or (healSess and healSess.durationSeconds)
                or nil
    res.damage   = dmgSrc  and dmgSrc.totalAmount  or nil
    res.healing  = healSrc and healSrc.totalAmount or nil
    res.absorbs  = absSrc  and absSrc.totalAmount  or nil
    res.interrupts = intSrc and intSrc.totalAmount or nil
    res.dispels    = disSrc and disSrc.totalAmount or nil
    res.damageTaken = dtSrc and dtSrc.totalAmount  or nil
    return res
end

-- Format a value that might be a SecretValue (PvP). SecretValues can't be
-- divided / compared / formatted by us — defer to AbbreviateNumbers which
-- handles them natively. Plain numbers use the user-configured format.
local function fmtMaybeSecret(v, fmt)
    if v == nil then return "0" end
    if issecretvalue and issecretvalue(v) then
        return Utils.AbbreviateSecret(v)
    end
    return Utils.FormatNumber(v, fmt or "SHORT")
end

-- Divide-by-duration safely, returns a string. SecretValues can't be divided.
local function fmtRate(v, duration, fmt)
    if v == nil then return "0" end
    if issecretvalue and issecretvalue(v) then return "?" end
    if not duration or duration <= 0 then duration = 1 end
    return Utils.FormatNumber(v / duration, fmt or "SHORT")
end

-- Pick the freshest value: live C_DamageMeter response > database actor field.
local function pick(live, dbVal)
    if live ~= nil then return live end
    return dbVal
end

function Tooltip:ShowActorTooltip(anchor, actor)
    if not actor then return end

    if not self.frame then
        self:Initialize()
    end

    self:Clear()

    local DB = EDM.Database
    local segment = DB and DB.Data and DB.Data.currentSegment
    local dbDuration = segment and DB:GetSegmentDuration(segment) or 1
    if dbDuration == 0 then dbDuration = 1 end

    -- On Retail, query C_DamageMeter live for THIS source so we don't show
    -- the zeroed stub values that UpdateBarsFromDamageMeter writes into
    -- bar.actorData. live.duration also comes from C_DamageMeter so it
    -- matches what the bars are rendering.
    local live = fetchLiveSourceStats(actor)
    local duration = (live and live.duration) or dbDuration
    if duration == 0 then duration = 1 end

    local headerLine = self:AddLine(actor.name, Utils.GetClassColor(actor.class))
    EDM_SF(headerLine, self.headerFont, self.headerFontSize, "OUTLINE")

    self:AddLine(" ")

    local aDmg     = pick(live and live.damage,     actor.damage     or 0)
    local aHeal    = pick(live and live.healing,    actor.healing    or 0)
    local aOH      = actor.overhealing or 0
    local aAbs     = pick(live and live.absorbs,    actor.absorbs    or 0)
    local aDT      = pick(live and live.damageTaken, actor.damageTaken or 0)
    local aInts    = pick(live and live.interrupts, actor.interrupts or 0)
    local aDis     = pick(live and live.dispels,    actor.dispels    or 0)

    self:AddLine(string.format(L("Damage: %s (%s/s)"),
        fmtMaybeSecret(aDmg),
        fmtRate(aDmg, duration)
    ), 1, 0.5, 0.5)

    self:AddLine(string.format(L("Healing: %s (%s/s)"),
        fmtMaybeSecret(aHeal),
        fmtRate(aHeal, duration)
    ), 0.5, 1, 0.5)

    if aOH and (type(aOH) == "number" and aOH > 0) then
        self:AddLine(string.format(L("Overhealing: %s"), Utils.FormatNumber(aOH)),
            0.7, 0.7, 0.7)
    end

    if aAbs and ((issecretvalue and issecretvalue(aAbs)) or (type(aAbs) == "number" and aAbs > 0)) then
        self:AddLine(string.format(L("Absorbs: %s"), fmtMaybeSecret(aAbs)), 0.9, 0.9, 0.5)
    end

    if aDT and ((issecretvalue and issecretvalue(aDT)) or (type(aDT) == "number" and aDT > 0)) then
        self:AddLine(string.format(L("Damage Taken: %s"), fmtMaybeSecret(aDT)), 1, 0.3, 0.3)
    end

    self:AddLine(" ")

    -- Interrupts / dispels: prefer live (numeric), fall back to db.
    local intsNum = (type(aInts) == "number" and aInts) or (actor.interrupts or 0)
    local disNum  = (type(aDis)  == "number" and aDis)  or (actor.dispels or 0)
    self:AddLine(string.format(L("Deaths: %d  Interrupts: %d  Dispels: %d"),
        actor.deaths or 0, intsNum, disNum
    ), 0.8, 0.8, 0.8)

    local topAbility = nil
    local topDamage = 0
    for spellId, ability in pairs(actor.abilities or {}) do
        if (ability.damage or 0) > topDamage then
            topDamage = ability.damage or 0
            topAbility = ability
        end
    end

    if topAbility then
        self:AddLine(" ")
        self:AddLine(string.format(L("Top Ability: %s (%s)"),
            topAbility.name,
            Utils.FormatNumber(topAbility.damage)
        ), 0.7, 0.7, 1)
    end

    self:AddLine(" ")
    self:AddLine(L("Click for details"), 0.5, 0.5, 0.5)
    self:AddLine(L("Right-click to change mode"), 0.5, 0.5, 0.5)

    self:Layout()
    self:SetPosition(anchor)
    self.frame:Show()
end

function Tooltip:Layout()
    local maxWidth = 0
    local totalHeight = self.padding

    for i, line in ipairs(self.lines) do
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", self.frame, "TOPLEFT", self.padding, -totalHeight)

        local width = line:GetStringWidth()
        if width > maxWidth then
            maxWidth = width
        end

        totalHeight = totalHeight + line:GetStringHeight() + 2
    end

    totalHeight = totalHeight + self.padding

    self.frame:SetSize(maxWidth + self.padding * 2, totalHeight)
end

function Tooltip:SetPosition(anchor)
    if not anchor then
        self.frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 10, 10)
        return
    end

    local x, y = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    x, y = x / scale, y / scale

    local screenWidth = GetScreenWidth()
    local screenHeight = GetScreenHeight()
    local tooltipWidth = self.frame:GetWidth()
    local tooltipHeight = self.frame:GetHeight()

    -- default: right+above cursor; flip if it would leave the screen
    local xOffset, yOffset = 15, 15
    if x + xOffset + tooltipWidth > screenWidth then
        xOffset = -tooltipWidth - 15
    end
    if y + yOffset + tooltipHeight > screenHeight then
        yOffset = -tooltipHeight - 15
    end

    self.frame:ClearAllPoints()
    self.frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x + xOffset, y + yOffset)
end

function Tooltip:Hide()
    if self.frame then
        self.frame:Hide()
    end
end

function Tooltip:ShowAbilityTooltip(anchor, ability, actor)
    if not ability then return end

    if not self.frame then
        self:Initialize()
    end

    self:Clear()

    self:AddLine(ability.name, 1, 1, 1)
    self:AddLine(" ")

    if (ability.damage or 0) > 0 then
        self:AddLine(string.format(L("Total Damage: %s"), Utils.FormatNumber(ability.damage or 0)), 1, 0.5, 0.5)
        self:AddLine(string.format(L("Hits: %d (Crits: %d)"), ability.damageHits or 0, ability.damageCrits or 0), 0.8, 0.8, 0.8)

        if (ability.damageHits or 0) > 0 then
            local avgDamage = (ability.damage or 0) / ability.damageHits
            local critPercent = ((ability.damageCrits or 0) / ability.damageHits) * 100
            self:AddLine(string.format(L("Average: %s | Crit: %.1f%%"),
                Utils.FormatNumber(avgDamage), critPercent), 0.8, 0.8, 0.8)
        end

        if (ability.damageMin or 0) > 0 then
            self:AddLine(string.format(L("Min: %s | Max: %s"),
                Utils.FormatNumber(ability.damageMin or 0),
                Utils.FormatNumber(ability.damageMax or 0)), 0.7, 0.7, 0.7)
        end
    end

    if (ability.healing or 0) > 0 then
        self:AddLine(" ")
        self:AddLine(string.format(L("Total Healing: %s"), Utils.FormatNumber(ability.healing or 0)), 0.5, 1, 0.5)
        self:AddLine(string.format(L("Hits: %d (Crits: %d)"), ability.healingHits or 0, ability.healingCrits or 0), 0.8, 0.8, 0.8)

        if (ability.overhealing or 0) > 0 then
            self:AddLine(string.format(L("Overhealing: %s"), Utils.FormatNumber(ability.overhealing or 0)), 0.7, 0.7, 0.7)
        end
    end

    local totalMisses = 0
    for missType, count in pairs(ability.misses or {}) do
        totalMisses = totalMisses + count
    end

    if totalMisses > 0 then
        self:AddLine(" ")
        self:AddLine(L("Misses:"), 0.8, 0.8, 0.8)
        for missType, count in pairs(ability.misses) do
            if count > 0 then
                self:AddLine(string.format("  %s: %d", missType, count), 0.7, 0.7, 0.7)
            end
        end
    end

    self:Layout()
    self:SetPosition(anchor)
    self.frame:Show()
end
