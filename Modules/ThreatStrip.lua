--[[
    EpicDamageMeter - Threat Strip
    A small list of who has how much threat on the enemy you are targeting (or
    your focus): one bar per group member, the strongest first, with the point
    at which you would pull and a warning when you are close to it.

    Two readings, as in the reference's threat tool:
      weighted   what the game shows on its own threat display: the tank sits at
                 100% and you take the enemy at 100% of the tank's threat
      absolute   raw percent of the tank's threat: a melee attacker pulls at
                 110%, a ranged one at 130%; "pull at" rows mark both

    The numbers come from Modules/Threat (Threat:Read), which hands back plain
    numbers or nothing -- where the game protects them (some combat situations on
    Retail) the strip says so instead of showing zeros.
]]

local ADDON_NAME, EDM = ...

local Tools = EDM.Tools
if not Tools then return end
local Utils = EDM.Utils
local L = Tools.L

local TS = {}
EDM.ThreatStrip = TS

local ROW_H   = 16
local POOL    = 14
local WIDTH   = 310
local TICK    = 0.4
local ALERT_AT = 90        -- percent of the tank's threat, for non-tanks
local ALERT_EVERY = 5      -- seconds between warnings

local plain = Tools.Plain
local WHITE8 = "Interface\\Buttons\\WHITE8X8"

local function S()
    return Tools.Section("threatStrip", {
        absolute = false, focus = false, classColors = true, alert = false, hidePull = false,
    })
end

-- The classic bosses whose big hit wipes the tank's threat (an off-tank has to
-- stay below ~91% of it). Name of the boss' npc id -> the spell, for the label.
local GOUGE = { [15687] = 29425, [22948] = 40491, [25165] = 45256 }

local function NpcId(unit)
    local guid = plain(UnitGUID(unit))
    if type(guid) ~= "string" then return nil end
    local id = select(6, strsplit("-", guid))
    return tonumber(id)
end

local function SpellName(id)
    if C_Spell and C_Spell.GetSpellName then
        local ok, n = pcall(C_Spell.GetSpellName, id)
        if ok and n then return n end
    end
    if GetSpellInfo then
        local ok, n = pcall(GetSpellInfo, id)
        if ok and type(n) == "string" then return n end
    end
    return L("Gouge")
end

-- ── Gathering ───────────────────────────────────────────────────────────────

-- Returns entries sorted for display plus a note key when nothing readable.
function TS:Gather()
    local Threat = EDM.Modules and EDM.Modules.Threat
    if not (Threat and Threat.Read and Threat.ReferenceMob) then return nil, "unavailable" end
    local s = S()
    local mob = Threat:ReferenceMob(s.focus)
    if not mob then return nil, "notarget" end

    local entries, seen = {}, 0
    for _, unit in ipairs(Tools.GroupUnits()) do
        if plain(UnitExists(unit)) then
            seen = seen + 1
            local status, pct, raw, val = Threat:Read(unit, mob)
            if status ~= nil then
                local role = UnitGroupRolesAssigned and plain(UnitGroupRolesAssigned(unit)) or "NONE"
                local _, class = UnitClass(unit)
                entries[#entries + 1] = {
                    name = UnitName(unit), unit = unit, class = plain(class), role = role or "NONE",
                    status = status, pct = pct, raw = raw, value = val,
                    tanking = status >= 2,
                    isMe = (unit == "player") or (plain(UnitIsUnit(unit, "player")) == true),
                }
            end
        end
    end
    if #entries == 0 then
        return nil, (seen > 0 and InCombatLockdown()) and "hidden" or "nothreat"
    end

    local key = s.absolute and "raw" or "pct"
    table.sort(entries, function(a, b) return (a[key] or 0) > (b[key] or 0) end)

    -- the tank's absolute threat, even when the tank is not in the group
    local lead = entries[1]
    local tankAbs = (lead.raw and lead.raw > 0 and lead.value) and (lead.value / (lead.raw / 100)) or nil
    local hasTank = false
    for _, e in ipairs(entries) do if e.tanking then hasTank = true break end end
    return entries, nil, { mob = mob, tankAbs = tankAbs, hasTank = hasTank, key = key }
end

-- The rows to draw: the dummy lines (pull points, the tank) among the players.
function TS:BuildRows(entries, ctx)
    local s = S()
    local rows = {}
    local me
    for _, e in ipairs(entries) do if e.isMe then me = e break end end

    local scale = 1
    if s.absolute then
        scale = math.max((entries[1].raw or 0) / 100, s.hidePull and 1 or 1.3, 1)
    end

    local function dummy(text, right, frac, r, g, b, tex, coords)
        rows[#rows + 1] = { label = text, right = right, frac = frac, r = r, g = g, b = b, tex = tex, coords = coords }
    end

    local added = { melee = false, ranged = false, tank = false, pull = false, gouge = false }
    local gougeSpell = (not EDM.isRetail and not EDM.isForever) and GOUGE[NpcId(ctx.mob) or 0] or nil
    local gougeAt
    if gougeSpell then
        for _, e in ipairs(entries) do
            if not e.tanking and e.value then gougeAt = e.value / 1.1 break end
        end
    end

    local tankAbs = ctx.tankAbs

    for _, e in ipairs(entries) do
        local pct = e[ctx.key] or 0

        if not s.hidePull and not s.absolute and not added.pull and me and (me.pct or 0) > 0 and not me.tanking
           and me.value and me.pct > 0 then
            local pullAt = me.value * (100 / me.pct)
            local r, g = Tools.PercentColor(me.pct)
            dummy(L("You pull at"), string.format("+%s (%.1f%%)", Utils.FormatNumber(pullAt - me.value), 100 - me.pct),
                me.pct / scale, r, g, 0, "Interface\\PVPFrame\\Icon-Combat")
            added.pull = true
        end
        if not s.hidePull and s.absolute and tankAbs then
            if not added.ranged and pct < 130 then
                dummy(L("Ranged pull at"), string.format("%s (130%%)", Utils.FormatNumber(tankAbs * 1.3)),
                    130 / scale, 1, 0, 0, "Interface\\PaperDoll\\UI-PaperDoll-Slot-Ranged")
                added.ranged = true
            end
            if not added.melee and pct < 110 then
                dummy(L("Melee pull at"), string.format("%s (110%%)", Utils.FormatNumber(tankAbs * 1.1)),
                    110 / scale, 1, 0, 0, "Interface\\PaperDoll\\UI-PaperDoll-Slot-MainHand")
                added.melee = true
            end
        end
        if not ctx.hasTank and not added.tank and tankAbs and (not s.absolute or (e.value or 0) < tankAbs) then
            dummy(L("Current Tank"), string.format("%s (100%%)", Utils.FormatNumber(tankAbs)),
                100 / scale, 0, 1, 0, "Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES", "TANK")
            added.tank = true
        end
        if gougeAt and not added.gouge and (e.value or 0) < gougeAt and tankAbs then
            local gp = gougeAt * 100 / tankAbs
            dummy(string.format("%s %s", SpellName(gougeSpell), L("pull at")),
                string.format("%s (%.1f%%)", Utils.FormatNumber(gougeAt), gp), gp / scale, 1, 0, 0)
            added.gouge = true
        end

        local r, g, b = 1, 1, 1
        if s.classColors and e.class then
            r, g, b = Tools.ClassColor(e.class)
        else
            r, g = Tools.PercentColor(pct)
            b = 0
        end
        rows[#rows + 1] = {
            label = e.name, right = string.format("%s (%.1f%%)", Utils.FormatNumber(e.value or 0), pct),
            frac = pct / scale, r = r, g = g, b = b, role = e.role, isMe = e.isMe, tanking = e.tanking,
        }
    end
    return rows
end

-- ── Window ──────────────────────────────────────────────────────────────────

local function NewRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(ROW_H)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(1, 1, 1, 0.05)
    row.bar = CreateFrame("StatusBar", nil, row)
    row.bar:SetPoint("TOPLEFT", 16, 0)
    row.bar:SetPoint("BOTTOMRIGHT", 0, 0)
    row.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    row.bar:SetMinMaxValues(0, 1)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(14, 14)
    row.icon:SetPoint("LEFT", 1, 0)
    row.name = row.bar:CreateFontString(nil, "OVERLAY")
    Tools.SetFont(row.name, 9, "OUTLINE")
    row.name:SetPoint("LEFT", 4, 0)
    row.name:SetWidth(120)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.right = row.bar:CreateFontString(nil, "OVERLAY")
    Tools.SetFont(row.right, 9, "OUTLINE")
    row.right:SetPoint("RIGHT", -4, 0)
    row.right:SetJustifyH("RIGHT")
    row:Hide()
    return row
end

function TS:Build()
    if self.frame then return self.frame end
    local f = Tools:NewWindow("ThreatStrip", "Threat Strip", WIDTH, 120, "tool_threat")
    self.frame = f

    f.rows = {}
    for i = 1, POOL do
        local row = NewRow(f.body)
        row:SetPoint("TOPLEFT", 4, -4 - (i - 1) * (ROW_H + 1))
        row:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * (ROW_H + 1))
        f.rows[i] = row
    end

    f.note = Tools.NewEmpty(f.body, "empty_target")
    f.note:SetPoint("TOPLEFT", 10, -6)
    f.note:SetPoint("TOPRIGHT", -10, -6)

    f:SetScript("OnShow", function() TS._acc = TICK; TS:Tick() end)
    f:SetScript("OnUpdate", function(_, elapsed)
        TS._acc = (TS._acc or 0) + elapsed
        if TS._acc >= TICK then TS._acc = 0; TS:Tick() end
    end)
    return f
end

local NOTES = {
    unavailable = "Threat is not available on this client.",
    notarget    = "Target an enemy to see who has its attention.",
    nothreat    = "Nobody has threat on this enemy yet.",
    hidden      = "The game hides threat values in this situation.",
}

function TS:Tick()
    local f = self.frame
    if not f or not f:IsShown() then return end
    local ok, entries, note, ctx = pcall(self.Gather, self)
    if not ok then
        if Utils.LogError then Utils.LogError("UI", "ThreatStrip: " .. tostring(entries)) end
        entries, note = nil, "unavailable"
    end

    if not entries then
        for _, r in ipairs(f.rows) do r:Hide() end
        f.note:SetText(L(NOTES[note] or NOTES.nothreat))
        f.note:Show()
        f:SetHeight(26 + 138)
        return
    end
    f.note:Hide()

    local rows = self:BuildRows(entries, ctx)
    local count = math.min(#rows, POOL)
    for i = 1, POOL do
        local row, d = f.rows[i], rows[i]
        if d and i <= count then
            row.name:SetText(d.label or "?")
            row.right:SetText(d.right or "")
            row.bar:SetValue(math.max(0, math.min(1, d.frac or 0)))
            row.bar:SetStatusBarColor(d.r or 1, d.g or 1, d.b or 1, d.isMe and 0.95 or 0.7)
            if d.tex then
                row.icon:SetTexture(d.tex)
                if d.coords and GetTexCoordsForRoleSmallCircle then
                    local okc, l, r, t, b = pcall(GetTexCoordsForRoleSmallCircle, d.coords)
                    if okc and l then row.icon:SetTexCoord(l, r, t, b) else row.icon:SetTexCoord(0, 1, 0, 1) end
                else
                    row.icon:SetTexCoord(0, 1, 0, 1)
                end
                row.icon:Show()
            elseif d.role then
                Tools.SetRoleIcon(row.icon, d.role)
            else
                row.icon:Hide()
            end
            row:Show()
        else
            row:Hide()
        end
    end
    f:SetHeight(26 + 8 + count * (ROW_H + 1) + 6)

    -- a warning while you are close to pulling
    if S().alert then
        for _, e in ipairs(entries) do
            if e.isMe and not e.tanking and e.role ~= "TANK" and (e.pct or 0) >= ALERT_AT then
                local now = GetTime()
                if not self._alertAt or now - self._alertAt >= ALERT_EVERY then
                    self._alertAt = now
                    if PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then
                        pcall(PlaySound, SOUNDKIT.RAID_WARNING)
                    end
                end
            end
        end
    end
end

function TS:Toggle()
    local f = self:Build()
    if f:IsShown() then f:Hide() else f:Show() end
end

Tools:Register({
    id = "threat",
    name = "Threat Strip",
    icon = "tool_threat",
    desc = "Who has how much threat on your target (or focus), the point where you would pull, and a warning when you get close.",
    slash = { "threat", "strip" },
    open = function() TS:Toggle() end,
    options = {
        { label = "Show absolute threat",
          tip = "Off: the game's weighted percentages, the enemy switches at 100%. On: raw percent of the tank's threat, the enemy switches at 110% in melee and 130% at range.",
          get = function() return S().absolute end,
          set = function(v) S().absolute = v and true or false end },
        { label = "Track the focus target",
          get = function() return S().focus end,
          set = function(v) S().focus = v and true or false end },
        { label = "Use class colors",
          get = function() return S().classColors end,
          set = function(v) S().classColors = v and true or false end },
        { label = "Hide the pull rows",
          get = function() return S().hidePull end,
          set = function(v) S().hidePull = v and true or false end },
        { label = "Play a sound at high threat",
          tip = "Not for tanks.",
          get = function() return S().alert end,
          set = function(v) S().alert = v and true or false end },
    },
})
