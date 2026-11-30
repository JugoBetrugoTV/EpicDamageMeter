--[[
    EpicDamageMeter - DeathRecap
    Styled death recap window.

    Strategy: we hook Blizzard's DeathRecapFrame_OpenRecap and, when it is
    about to show a recap, build our own gradient-pill styled panel using
    the events returned by DeathRecap_GetEvents(recapID). Blizzard's own
    Recap1-5 lines get hidden so the stock frame is blank beneath ours.

    Visual language matches the Settings redesign:
      ACCENT      = sky blue  (0.48, 0.72, 1.00)
      ACCENT_HOT  = violet    (0.60, 0.50, 1.00)
]]

local ADDON_NAME, EDM = ...
EDM.UI = EDM.UI or {}
EDM.UI.DeathRecap = {}
local DR = EDM.UI.DeathRecap

local function L(key)
    local t = _G.EpicDamageMeter_Locale
    if t and t[key] then return t[key] end
    return key
end

-- Palette ------------------------------------------------------------
local ACCENT      = {0.48, 0.72, 1.00}
local ACCENT_HOT  = {0.60, 0.50, 1.00}
local ROW_BG_TOP  = {0.10, 0.11, 0.14, 0.92}
local ROW_BG_BOT  = {0.05, 0.05, 0.07, 0.92}
local TEXT_PRIMARY = {0.95, 0.96, 0.98, 1}
local TEXT_DIM     = {0.70, 0.74, 0.82, 1}

local NUM_LINES      = 5
local LINE_H         = 34
local FRAME_W        = 360
local PAD            = 10

-- Safe helpers -------------------------------------------------------
local function SafePCall(fn, ...)
    if not fn then return nil end
    local ok, v1, v2, v3, v4, v5, v6, v7, v8, v9 = pcall(fn, ...)
    if not ok then return nil end
    return v1, v2, v3, v4, v5, v6, v7, v8, v9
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

local function GetClassColorForName(name)
    if not name then return 1, 1, 1 end
    for i = 1, 40 do
        local unit = (i == 1 and "player") or "raid" .. (i - 1)
        if UnitExists(unit) and UnitName(unit) == name then
            local _, cls = UnitClass(unit)
            local c = cls and RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
            if c then return c.r, c.g, c.b end
        end
    end
    return 0.85, 0.85, 0.90
end

-- Backdrop utilities -------------------------------------------------
local function ApplyPillBackdrop(frame, r1, g1, b1, a1, r2, g2, b2, a2)
    if not frame.bg then
        local t = frame:CreateTexture(nil, "BACKGROUND")
        t:SetAllPoints()
        t:SetColorTexture(1, 1, 1, 1)
        frame.bg = t
    end
    EDM_SG(frame.bg, "VERTICAL", r1, g1, b1, a1, r2, g2, b2, a2)
end

local function ApplyHairline(frame)
    if not frame.hair then
        local t = frame:CreateTexture(nil, "BORDER")
        t:SetPoint("TOPLEFT", 1, -1)
        t:SetPoint("TOPRIGHT", -1, -1)
        t:SetHeight(1)
        t:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.25)
        frame.hair = t
    end
end

-- Line builder -------------------------------------------------------
local function CreateRecapLine(parent, index)
    local row = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    row:SetSize(FRAME_W - PAD * 2, LINE_H)
    row:SetPoint("TOPLEFT", PAD, -(30 + (index - 1) * (LINE_H + 3)))
    ApplyPillBackdrop(row, ROW_BG_TOP[1], ROW_BG_TOP[2], ROW_BG_TOP[3], ROW_BG_TOP[4],
                          ROW_BG_BOT[1], ROW_BG_BOT[2], ROW_BG_BOT[3], ROW_BG_BOT[4])
    ApplyHairline(row)

    -- Left violet→blue gradient stripe
    local stripe = row:CreateTexture(nil, "ARTWORK")
    stripe:SetPoint("TOPLEFT", 0, 0)
    stripe:SetPoint("BOTTOMLEFT", 0, 0)
    stripe:SetWidth(3)
    stripe:SetColorTexture(1, 1, 1, 1)
    EDM_SG(stripe, "VERTICAL", ACCENT_HOT[1], ACCENT_HOT[2], ACCENT_HOT[3], 0.85, ACCENT[1], ACCENT[2], ACCENT[3], 0.85)
    row.stripe = stripe

    -- Spell icon
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(LINE_H - 8, LINE_H - 8)
    icon:SetPoint("LEFT", 8, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.icon = icon

    local iconBorder = row:CreateTexture(nil, "OVERLAY")
    iconBorder:SetPoint("TOPLEFT", icon, -1, 1)
    iconBorder:SetPoint("BOTTOMRIGHT", icon, 1, -1)
    iconBorder:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.35)
    iconBorder:SetDrawLayer("OVERLAY", -1)

    -- Time stamp (e.g. "-3.4s")
    local timeText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    timeText:SetPoint("LEFT", icon, "RIGHT", 6, 8)
    timeText:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    row.timeText = timeText

    -- Spell name
    local spellText = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    spellText:SetPoint("LEFT", icon, "RIGHT", 6, -6)
    spellText:SetTextColor(TEXT_PRIMARY[1], TEXT_PRIMARY[2], TEXT_PRIMARY[3], 1)
    row.spellText = spellText

    -- Damage amount (right-aligned)
    local dmgText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    dmgText:SetPoint("RIGHT", -8, 6)
    dmgText:SetJustifyH("RIGHT")
    row.dmgText = dmgText

    -- Source + HP % (right side, smaller)
    local sourceText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    sourceText:SetPoint("RIGHT", -8, -8)
    sourceText:SetJustifyH("RIGHT")
    sourceText:SetTextColor(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 1)
    row.sourceText = sourceText

    return row
end

-- Main frame ---------------------------------------------------------
function DR:GetFrame()
    if self.frame then return self.frame end

    local f = CreateFrame("Frame", "EpicDamageMeterDeathRecap", UIParent, "BackdropTemplate")
    f:SetFrameStrata("DIALOG")
    f:SetSize(FRAME_W, 30 + NUM_LINES * (LINE_H + 3) + 38)
    f:SetPoint("CENTER", 0, 80)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    f:Hide()

    ApplyPillBackdrop(f, 0.08, 0.08, 0.11, 0.97, 0.02, 0.02, 0.04, 0.97)

    -- Top border halo
    local halo = f:CreateTexture(nil, "BORDER")
    halo:SetPoint("TOPLEFT", 0, 0)
    halo:SetPoint("TOPRIGHT", 0, 0)
    halo:SetHeight(2)
    halo:SetColorTexture(1, 1, 1, 1)
    EDM_SG(halo, "HORIZONTAL", ACCENT_HOT[1], ACCENT_HOT[2], ACCENT_HOT[3], 0.85, ACCENT[1], ACCENT[2], ACCENT[3], 0.85)

    -- Title
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", PAD, -8)
    title:SetText(L("Death Recap"))
    title:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    f.title = title

    -- Subtitle (player name / time)
    local subtitle = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    subtitle:SetPoint("TOPRIGHT", -PAD - 20, -12)
    subtitle:SetJustifyH("RIGHT")
    subtitle:SetTextColor(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 1)
    f.subtitle = subtitle

    -- Close button
    local close = CreateFrame("Button", nil, f)
    close:SetSize(16, 16)
    close:SetPoint("TOPRIGHT", -6, -6)
    local x = close:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    x:SetAllPoints()
    x:SetText("×")
    x:SetTextColor(0.85, 0.85, 0.90, 0.8)
    close:SetScript("OnClick", function() f:Hide() end)
    close:SetScript("OnEnter", function() x:SetTextColor(1, 0.4, 0.4, 1) end)
    close:SetScript("OnLeave", function() x:SetTextColor(0.85, 0.85, 0.90, 0.8) end)

    -- Lines
    f.lines = {}
    for i = 1, NUM_LINES do
        f.lines[i] = CreateRecapLine(f, i)
    end

    self.frame = f
    return f
end

-- Populate from Blizzard's DeathRecap_GetEvents --------------------
function DR:Show(recapID)
    local f = self:GetFrame()

    local events = SafePCall(DeathRecap_GetEvents, recapID)
    if type(events) ~= "table" or #events == 0 then
        f.subtitle:SetText(L("No recent damage recorded"))
        for i = 1, NUM_LINES do
            f.lines[i]:Hide()
        end
        f:Show()
        return
    end

    -- Sort newest-damage first (Blizzard already returns in order; use as-is
    -- but clamp to NUM_LINES), show biggest hits
    local playerName = UnitName("player") or "You"
    f.subtitle:SetText(playerName)

    local now = GetTime and GetTime() or 0
    local shown = 0
    for i = 1, math.min(#events, NUM_LINES) do
        local ev = events[i]
        local row = f.lines[i]
        if row and type(ev) == "table" then
            -- Blizzard stores: spellID, spellName, texture, amount, damageType,
            -- resisted, blocked, absorbed, critical, glancing, crushing,
            -- offhand, physical, timestamp, hpPercent, currentHP, maxHP, event,
            -- caster, school. Access defensively.
            local icon = ev.texture
            if not icon and ev.spellID then
                local info = C_Spell and C_Spell.GetSpellInfo and SafePCall(C_Spell.GetSpellInfo, ev.spellID)
                if type(info) == "table" then icon = info.iconID end
            end
            row.icon:SetTexture(icon or 136243) -- fallback: inv_misc_questionmark

            local spellName = ev.spellName or "Melee"
            row.spellText:SetText(spellName)

            local amount = tonumber(ev.amount) or 0
            row.dmgText:SetText("-" .. FormatNumber(amount))
            row.dmgText:SetTextColor(1, 0.35, 0.35, 1)
            if ev.critical then
                row.dmgText:SetTextColor(1, 0.85, 0.35, 1)
            end

            -- Time delta
            local ts = tonumber(ev.timestamp) or 0
            local dt = (now > 0 and ts > 0) and (ts - now) or 0
            if dt < 0 then
                row.timeText:SetText(string.format("%.1fs", dt))
            else
                row.timeText:SetText("")
            end

            -- Source + HP%
            local src = ev.caster or "Unknown"
            local hp = tonumber(ev.hpPercent)
            local hpStr = hp and string.format("  %d%% HP", math.floor(hp)) or ""
            local r, g, b = GetClassColorForName(src)
            row.sourceText:SetText(string.format("|cff%02x%02x%02x%s|r%s",
                r * 255, g * 255, b * 255, src, hpStr))

            row:Show()
            shown = shown + 1
        end
    end
    for i = shown + 1, NUM_LINES do
        f.lines[i]:Hide()
    end

    f:Show()
end

-- Install Blizzard hook ---------------------------------------------
function DR:Initialize()
    local enabled = EDM.db and EDM.db.profile and EDM.db.profile.deathRecap
        and EDM.db.profile.deathRecap.enabled
    if enabled == false then return end

    local function hookOpen()
        if DR._openHooked then return end
        if type(DeathRecapFrame_OpenRecap) ~= "function" then return end
        hooksecurefunc("DeathRecapFrame_OpenRecap", function(recapID)
            -- Suppress Blizzard's stock lines visually so ours is the
            -- focus. Guard each in pcall — some may not exist.
            local drf = DeathRecapFrame
            if drf then
                for i = 1, 5 do
                    local line = drf["Recap" .. i]
                    if line then pcall(line.Hide, line) end
                end
                pcall(drf.Hide, drf)
            end
            DR:Show(recapID)
        end)
        DR._openHooked = true
    end

    if type(DeathRecap_LoadUI) == "function" then
        hooksecurefunc("DeathRecap_LoadUI", hookOpen)
    end
    hookOpen() -- In case it's already loaded
end

-- Public test helper
function DR:Test()
    local f = self:GetFrame()
    f.subtitle:SetText(UnitName("player") or "You")
    for i = 1, NUM_LINES do
        local row = f.lines[i]
        row.icon:SetTexture(136243)
        row.spellText:SetText(L("Test Spell") .. " " .. i)
        row.dmgText:SetText("-" .. FormatNumber(math.random(50000, 500000)))
        row.dmgText:SetTextColor(1, 0.35, 0.35, 1)
        row.timeText:SetText(string.format("%.1fs", -i * 0.7))
        row.sourceText:SetText("|cffff4444" .. L("Enemy") .. "|r  " .. (100 - i * 18) .. "% HP")
        row:Show()
    end
    f:Show()
end
