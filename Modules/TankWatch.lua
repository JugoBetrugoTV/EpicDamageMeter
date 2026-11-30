--[[
    EpicDamageMeter - Tank Watch
    The tanks of the group in one small window: health, incoming heals and
    absorbs, optionally the power bar, and the debuffs on each of them with
    stack count and time left.

    Tanks are the units with the tank role; in a raid also the assigned main
    tanks; alone, yourself. Where a client has no roles, "Add target" pins the
    friendly player you are targeting.

    Health and the aura fields can be protected values in combat on current
    clients. They are only ever passed on to widgets (status bars, textures,
    cooldown frames), which take them as they are, and never compared or
    formatted by this file.
]]

local ADDON_NAME, EDM = ...

local Tools = EDM.Tools
if not Tools then return end
local Utils = EDM.Utils
local L = Tools.L

local TW = {}
EDM.TankWatch = TW

local MAX_TANKS   = 4
local DEBUFFS     = 5
local BLOCK_W     = 236
local ICON        = 26          -- the frame drawn over the spell icon is part of it
local WHITE8      = "Interface\\Buttons\\WHITE8X8"
local BAR_TEX     = "Interface\\TargetingFrame\\UI-StatusBar"

-- Debuffs that say nothing about tanking (the reference leaves them out too).
local IGNORED = {
    [80354] = true,   -- temporal displacement
    [57724] = true,   -- sated
    [6788]  = true,   -- weakened soul
    [124275] = true,  -- light stagger
    [124274] = true,  -- moderate stagger
}

local plain = Tools.Plain

local function S()
    return Tools.Section("tankWatch", { count = 2, showPower = false, showHeals = true, pinned = {} })
end

-- ── Finding the tanks ───────────────────────────────────────────────────────

local function ShortName(name)
    if type(name) ~= "string" then return nil end
    return (name:match("^([^%-]+)") or name):lower()
end

function TW:FindTanks()
    local out = {}
    local limit = math.max(1, math.min(MAX_TANKS, S().count or 2))

    if not IsInGroup() then
        out[1] = "player"
        return out
    end

    local pinned = {}
    for _, n in ipairs(S().pinned or {}) do pinned[ShortName(n) or ""] = true end

    local raid = IsInRaid()
    for _, unit in ipairs(Tools.GroupUnits()) do
        if #out >= limit then break end
        if plain(UnitExists(unit)) then
            local isTank = false
            if UnitGroupRolesAssigned then
                isTank = plain(UnitGroupRolesAssigned(unit)) == "TANK"
            end
            if not isTank and raid and GetPartyAssignment then
                local ok, v = pcall(GetPartyAssignment, "MAINTANK", unit)
                isTank = ok and plain(v) == true
            end
            if not isTank then
                local nm = ShortName(plain(UnitName(unit)))
                isTank = nm ~= nil and pinned[nm] == true
            end
            if isTank then out[#out + 1] = unit end
        end
    end
    return out
end

-- ── Block widgets ───────────────────────────────────────────────────────────

local function NewDebuff(parent, i)
    local d = CreateFrame("Frame", nil, parent)
    d:SetSize(ICON, ICON)
    d:SetPoint("LEFT", 2 + (i - 1) * (ICON + 2), 0)
    d.tex = d:CreateTexture(nil, "ARTWORK")
    d.tex:SetPoint("TOPLEFT", 4, -4)
    d.tex:SetPoint("BOTTOMRIGHT", -4, 4)
    d.tex:SetTexCoord(0.1, 0.9, 0.1, 0.9)
    d.cd = CreateFrame("Cooldown", nil, d, "CooldownFrameTemplate")
    d.cd:SetPoint("TOPLEFT", 4, -4)
    d.cd:SetPoint("BOTTOMRIGHT", -4, 4)
    d.cd:SetHideCountdownNumbers(false)
    -- the frame (Textures/aura_*): its colour says what kind of debuff it is
    d.frame = d:CreateTexture(nil, "OVERLAY")
    d.frame:SetAllPoints()
    d.frame:SetTexture(Tools.Tex("aura_normal"))
    d.stack = d:CreateFontString(nil, "OVERLAY")
    Tools.SetFont(d.stack, 10, "OUTLINE")
    d.stack:SetPoint("BOTTOMRIGHT", 1, 0)
    d.stack:SetTextColor(1, 0.9, 0.3, 1)
    d:EnableMouse(true)
    d:SetScript("OnEnter", function(self)
        if self.spellId then
            GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
            pcall(GameTooltip.SetSpellByID, GameTooltip, self.spellId)
            GameTooltip:Show()
        end
    end)
    d:SetScript("OnLeave", function() GameTooltip:Hide() end)
    d:Hide()
    return d
end

local function NewBlock(parent, index)
    local b = CreateFrame("Frame", nil, parent)
    b:SetSize(BLOCK_W, 70)

    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(0.06, 0.06, 0.09, 0.9)

    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(14, 14)
    b.icon:SetPoint("TOPLEFT", 4, -4)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    b.name = b:CreateFontString(nil, "OVERLAY")
    Tools.SetFont(b.name, 10, "OUTLINE")
    b.name:SetPoint("LEFT", b.icon, "RIGHT", 4, 0)
    b.name:SetWidth(110)
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)

    b.heals = b:CreateFontString(nil, "OVERLAY")
    Tools.SetFont(b.heals, 9, "OUTLINE")
    b.heals:SetPoint("TOPRIGHT", -4, -5)
    b.heals:SetJustifyH("RIGHT")
    b.heals:SetTextColor(0.5, 0.9, 0.55, 1)

    b.health = CreateFrame("StatusBar", nil, b)
    b.health:SetPoint("TOPLEFT", 4, -22)
    b.health:SetPoint("TOPRIGHT", -4, -22)
    b.health:SetHeight(20)
    b.health:SetStatusBarTexture(BAR_TEX)
    b.health:SetMinMaxValues(0, 1)
    b.health:SetValue(1)
    b.healthBg = b.health:CreateTexture(nil, "BACKGROUND")
    b.healthBg:SetAllPoints()
    b.healthBg:SetColorTexture(0, 0, 0, 0.55)
    b.healthText = b.health:CreateFontString(nil, "OVERLAY")
    Tools.SetFont(b.healthText, 10, "OUTLINE")
    b.healthText:SetPoint("CENTER")

    b.power = CreateFrame("StatusBar", nil, b)
    b.power:SetPoint("TOPLEFT", b.health, "BOTTOMLEFT", 0, -1)
    b.power:SetPoint("TOPRIGHT", b.health, "BOTTOMRIGHT", 0, -1)
    b.power:SetHeight(5)
    b.power:SetStatusBarTexture(BAR_TEX)
    b.power:SetMinMaxValues(0, 1)
    b.power:SetValue(0)
    b.powerBg = b.power:CreateTexture(nil, "BACKGROUND")
    b.powerBg:SetAllPoints()
    b.powerBg:SetColorTexture(0, 0, 0, 0.55)

    b.debuffRow = CreateFrame("Frame", nil, b)
    b.debuffRow:SetHeight(ICON)
    b.debuffs = {}
    for i = 1, DEBUFFS do b.debuffs[i] = NewDebuff(b.debuffRow, i) end

    b:Hide()
    return b
end

-- Lay out one block for the current options; returns its height.
local function LayoutBlock(b)
    local s = S()
    local y = 22 + 20 + 1
    if s.showPower then
        b.power:Show()
        y = y + 5 + 1
    else
        b.power:Hide()
    end
    b.debuffRow:ClearAllPoints()
    b.debuffRow:SetPoint("TOPLEFT", 4, -(y + 3))
    b.debuffRow:SetPoint("TOPRIGHT", -4, -(y + 3))
    b.heals:SetShown(s.showHeals and true or false)
    local h = y + 3 + ICON + 5
    b:SetHeight(h)
    return h
end

-- ── Updating ────────────────────────────────────────────────────────────────

-- A value that may be protected, as text: never compared, only formatted.
local function Text(v)
    if issecretvalue and issecretvalue(v) then return Utils.AbbreviateSecret(v) end
    if v == nil then return "" end
    return Utils.FormatNumber(v)
end

-- "Is there a value", without ever comparing one that may be protected.
local function Has(v)
    return type(v) ~= "nil"
end

function TW:SetUnit(b, unit)
    b.unit = unit
    local _, class = UnitClass(unit)
    class = plain(class)
    local r, g, bl = Tools.ClassColor(class)
    b.health:SetStatusBarColor(r, g, bl, 1)
    b.icon:SetTexture(Utils.GetClassIcon and Utils.GetClassIcon(class) or nil)
    b.name:SetText(UnitName(unit))
    b.name:SetTextColor(r, g, bl, 1)
end

function TW:UpdateHealth(b)
    local unit = b.unit
    if not unit then return end
    local okH, hp = pcall(UnitHealth, unit)
    local okM, mx = pcall(UnitHealthMax, unit)
    if okH and okM then
        b.health:SetMinMaxValues(0, mx)
        b.health:SetValue(hp)
        local pct = plain(hp) and plain(mx) and mx > 0 and math.floor(hp / mx * 100 + 0.5) or nil
        if pct then
            b.healthText:SetText(string.format("%s  %d%%", Text(hp), pct))
        else
            b.healthText:SetText(Text(hp))
        end
    end
    if plain(UnitIsDeadOrGhost(unit)) == true then
        b.health:SetValue(0)
        b.healthText:SetText(L("Dead"))
    end

    if S().showHeals then
        local okH2, heals, okS2, shields
        if UnitGetIncomingHeals then okH2, heals = pcall(UnitGetIncomingHeals, unit) end
        if UnitGetTotalAbsorbs then okS2, shields = pcall(UnitGetTotalAbsorbs, unit) end
        local hasH = okH2 and Has(heals)
        local hasS = okS2 and Has(shields)
        if hasH or hasS then
            b.heals:SetText(string.format("%s [%s]",
                hasH and Text(heals) or "0", hasS and Text(shields) or "0"))
        else
            b.heals:SetText("")
        end
    end

    if S().showPower then
        local okP, cur = pcall(UnitPower, unit)
        local okX, mxp = pcall(UnitPowerMax, unit)
        if okP and okX then
            b.power:SetMinMaxValues(0, mxp)
            b.power:SetValue(cur)
        end
        local _, token = UnitPowerType(unit)
        token = plain(token)
        local col = token and PowerBarColor and PowerBarColor[token]
        if col then b.power:SetStatusBarColor(col.r, col.g, col.b, 1) end
    end
end

function TW:UpdateAuras(b)
    local unit = b.unit
    if not unit then return end
    local shown = 0

    -- Which frame: boss debuff, magic, curse / poison / disease, or plain. The
    -- two fields can be protected in combat; then the frame stays plain.
    local function frameFor(isBoss, dispel)
        if type(isBoss) == "boolean" and not (issecretvalue and issecretvalue(isBoss)) and isBoss then
            return "aura_boss"
        end
        if type(dispel) == "string" and not (issecretvalue and issecretvalue(dispel)) then
            if dispel == "Magic" then return "aura_magic" end
            if dispel == "Curse" or dispel == "Poison" or dispel == "Disease" then return "aura_curse" end
        end
        return "aura_normal"
    end

    local function put(name, icon, count, duration, expires, spellId, isBoss, dispel)
        if shown >= DEBUFFS then return end
        local idPlain = not (issecretvalue and issecretvalue(spellId)) and Has(spellId)
        if idPlain and IGNORED[spellId] then return end
        shown = shown + 1
        local d = b.debuffs[shown]
        pcall(d.tex.SetTexture, d.tex, icon)
        d.frame:SetTexture(Tools.Tex(frameFor(isBoss, dispel)))
        d.spellId = idPlain and spellId or nil
        -- The stack count and the swipe take protected values as they are;
        -- a readable count of one is not worth showing.
        if issecretvalue and issecretvalue(count) then
            pcall(d.stack.SetText, d.stack, count)
        elseif type(count) == "number" and count > 1 then
            d.stack:SetText(count)
        else
            d.stack:SetText("")
        end
        if plain(duration) and plain(expires) then
            if duration > 0 then d.cd:SetCooldown(expires - duration, duration) else d.cd:Clear() end
        elseif d.cd.SetCooldownFromExpirationTime then
            pcall(d.cd.SetCooldownFromExpirationTime, d.cd, expires, duration)
        else
            d.cd:Clear()
        end
        d:Show()
    end

    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i = 1, 40 do
            if shown >= DEBUFFS then break end
            local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HARMFUL")
            if not ok or not a then break end
            if issecrettable and issecrettable(a) then break end
            put(a.name, a.icon, a.applications, a.duration, a.expirationTime, a.spellId, a.isBossAura, a.dispelName)
        end
    elseif UnitDebuff then
        for i = 1, 40 do
            if shown >= DEBUFFS then break end
            local name, icon, count, dtype, duration, expires, _, _, _, spellId, _, boss = UnitDebuff(unit, i)
            if not name then break end
            put(name, icon, count, duration, expires, spellId, boss, dtype)
        end
    end

    for i = shown + 1, DEBUFFS do
        b.debuffs[i].spellId = nil
        b.debuffs[i]:Hide()
    end
end

-- ── Window ──────────────────────────────────────────────────────────────────

function TW:Build()
    if self.frame then return self.frame end
    local f = Tools:NewWindow("TankWatch", "Tank Watch", BLOCK_W + 10, 140, "tool_tank")
    self.frame = f

    f.blocks = {}
    for i = 1, MAX_TANKS do f.blocks[i] = NewBlock(f.body, i) end

    f.empty = Tools.NewEmpty(f.body, "empty_tank")
    f.empty:SetPoint("TOPLEFT", 10, -8)
    f.empty:SetPoint("TOPRIGHT", -10, -8)

    f.addBtn = Tools.NewButton(f.body, L("Add target"), 100)
    f.addBtn:SetPoint("BOTTOMLEFT", 5, 6)
    f.addBtn:SetScript("OnClick", function() TW:PinTarget() end)

    f.clearBtn = Tools.NewButton(f.body, L("Clear pinned"), 100)
    f.clearBtn:SetPoint("LEFT", f.addBtn, "RIGHT", 6, 0)
    f.clearBtn:SetScript("OnClick", function()
        S().pinned = {}
        TW:Rebuild()
    end)

    f:SetScript("OnShow", function() TW:Rebuild() end)
    f:SetScript("OnHide", function() TW.units = {} end)
    f:SetScript("OnUpdate", function(_, elapsed)
        TW._acc = (TW._acc or 0) + elapsed
        if TW._acc < 0.15 then return end
        TW._acc = 0
        for _, b in ipairs(f.blocks) do
            if b:IsShown() then
                TW:UpdateHealth(b)
                if b._auraDirty then
                    b._auraDirty = false
                    TW:UpdateAuras(b)
                end
            end
        end
    end)
    return f
end

function TW:Rebuild()
    local f = self.frame
    if not f or not f:IsShown() then return end
    local tanks = self:FindTanks()
    self.units = {}
    local y = 6
    for i = 1, MAX_TANKS do
        local b = f.blocks[i]
        local unit = tanks[i]
        if unit and plain(UnitExists(unit)) then
            self:SetUnit(b, unit)
            local h = LayoutBlock(b)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 5, -y)
            b:Show()
            y = y + h + 4
            self.units[unit] = b
            self:UpdateHealth(b)
            self:UpdateAuras(b)
        else
            b.unit = nil
            b:Hide()
        end
    end
    if #tanks == 0 then
        f.empty:SetText(L("No tank found. Roles come from the group; or target a player and press Add target."))
        f.empty:Show()
        y = 130
    else
        f.empty:Hide()
    end
    f:SetHeight(26 + y + 34)
end

function TW:PinTarget()
    if not plain(UnitExists("target")) then return end
    if plain(UnitIsPlayer("target")) ~= true then return end
    local name = plain(UnitName("target"))
    if type(name) ~= "string" then return end
    local s = S()
    s.pinned = s.pinned or {}
    for _, n in ipairs(s.pinned) do
        if ShortName(n) == ShortName(name) then self:Rebuild() return end
    end
    table.insert(s.pinned, name)
    while #s.pinned > MAX_TANKS do table.remove(s.pinned, 1) end
    self:Rebuild()
end

function TW:Toggle()
    local f = self:Build()
    if f:IsShown() then f:Hide() else f:Show() end
end

-- ── Events (registered at load) ─────────────────────────────────────────────

TW.units = {}
local ev = CreateFrame("Frame")
ev:RegisterEvent("UNIT_AURA")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:RegisterEvent("PLAYER_ROLES_ASSIGNED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function(_, event, unit)
    local f = TW.frame
    if not f or not f:IsShown() then return end
    if event == "UNIT_AURA" then
        local b = unit and TW.units[unit]
        if b then b._auraDirty = true end
    else
        TW:Rebuild()
    end
end)

Tools:Register({
    id = "tank",
    name = "Tank Watch",
    icon = "tool_tank",
    desc = "The tanks of the group: health, incoming heals and absorbs, and the debuffs on each of them.",
    slash = { "tank", "tanks" },
    open = function() TW:Toggle() end,
    options = {
        { label = "Show incoming heals and absorbs",
          get = function() return S().showHeals end,
          set = function(v) S().showHeals = v and true or false; TW:Rebuild() end },
        { label = "Show the power bar",
          get = function() return S().showPower end,
          set = function(v) S().showPower = v and true or false; TW:Rebuild() end },
        { label = "Watch up to four tanks (two otherwise)",
          get = function() return (S().count or 2) >= 4 end,
          set = function(v) S().count = v and 4 or 2; TW:Rebuild() end },
    },
})
