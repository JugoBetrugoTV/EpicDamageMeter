--[[
    EpicDamageMeter - ArenaSummary
    Arena scoreboard shown after PVP_MATCH_COMPLETE.

    Primary data source: C_PvP.GetScoreInfo() — the same API WoW's
    default scoreboard uses. Fallback: CLEU segment.actors for older
    clients or when the API is unavailable.

    Match history: saved to EDM.db.profile.arenaHistory (last 50).
    Prev / Next navigation to browse past matches.
]]

local ADDON_NAME, EDM = ...
EDM.UI = EDM.UI or {}
EDM.UI.ArenaSummary = {}
local AS = EDM.UI.ArenaSummary

local issecretvalue = issecretvalue or function() return false end

local function L(key)
    local t = _G.EpicDamageMeter_Locale
    if t and t[key] then return t[key] end
    return key
end

-- Palette ------------------------------------------------------------
local ACCENT           = {0.48, 0.72, 1.00}
local ACCENT_HOT       = {0.60, 0.50, 1.00}
local FACTION_FRIENDLY = {0.40, 0.80, 1.00}
local FACTION_ENEMY    = {1.00, 0.45, 0.45}
local ROW_BG_TOP       = {0.10, 0.11, 0.14, 0.92}
local ROW_BG_BOT       = {0.05, 0.05, 0.07, 0.92}
local TEXT_PRIMARY     = {0.95, 0.96, 0.98, 1}
local TEXT_DIM         = {0.70, 0.74, 0.82, 1}

local WIN_W    = 790
local WIN_H    = 480
local ROW_H    = 26
local MAX_ROWS = 6
local MAX_HISTORY = 50

-- ════════════════════════════════════════════════════════════════════
--  Helpers
-- ════════════════════════════════════════════════════════════════════

local function SafePCall(fn, ...)
    if not fn then return nil end
    local ok, v1, v2, v3, v4, v5 = pcall(fn, ...)
    if not ok then return nil end
    return v1, v2, v3, v4, v5
end

local function FormatNumber(n)
    if EDM.Utils and EDM.Utils.FormatNumber then
        return EDM.Utils.FormatNumber(n or 0)
    end
    n = n or 0
    if n >= 1e6 then return string.format("%.1fM", n / 1e6) end
    if n >= 1e3 then return string.format("%.1fK", n / 1e3) end
    return tostring(math.floor(n))
end

local function ClassColor(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return 0.85, 0.85, 0.90
end

local function ApplyPillBackdrop(frame, r1, g1, b1, a1, r2, g2, b2, a2)
    if not frame.__bg then
        local t = frame:CreateTexture(nil, "BACKGROUND")
        t:SetAllPoints()
        t:SetColorTexture(1, 1, 1, 1)
        frame.__bg = t
    end
    EDM_SG(frame.__bg, "VERTICAL", r1, g1, b1, a1, r2, g2, b2, a2)
end

-- ════════════════════════════════════════════════════════════════════
--  Data collection
-- ════════════════════════════════════════════════════════════════════

--- Collect from WoW's PvP scoreboard API (accurate in arena) --------
local function CollectFromScoreboard()
    if not GetNumBattlefieldScores or not C_PvP or not C_PvP.GetScoreInfo then
        return nil, nil
    end

    local nScores = GetNumBattlefieldScores()
    if nScores == 0 then return nil, nil end

    local myFaction = GetBattlefieldArenaFaction and GetBattlefieldArenaFaction()
    if myFaction == nil then return nil, nil end

    local friendRows, enemyRows = {}, {}

    for i = 1, nScores do
        local info = C_PvP.GetScoreInfo(i)
        if info and info.name then
            local row = {
                name         = info.name or "?",
                class        = info.classToken,
                damage       = info.damageDone or 0,
                healing      = info.healingDone or 0,
                deaths       = info.deaths or 0,
                kills        = info.killingBlows or 0,
                rating       = info.rating or 0,
                ratingChange = info.ratingChange or 0,
                mmr          = info.prematchMMR or 0,
                dps          = 0,
                hps          = 0,
            }
            if info.faction == myFaction then
                friendRows[#friendRows + 1] = row
            else
                enemyRows[#enemyRows + 1] = row
            end
        end
    end

    if #friendRows == 0 and #enemyRows == 0 then return nil, nil end
    return friendRows, enemyRows
end

--- Fallback: CLEU segment.actors -----------------------------------
local function CollectFromSegment()
    -- Build roster maps for GUID classification
    local friendly, enemy = {}, {}
    local pg = UnitGUID("player")
    if pg then friendly[pg] = true end
    if IsInGroup() then
        local prefix = IsInRaid() and "raid" or "party"
        local n = GetNumGroupMembers() or 0
        for i = 1, n do
            local g = UnitGUID(prefix .. i)
            if g then friendly[g] = true end
        end
    end
    for i = 1, 5 do
        local g = SafePCall(UnitGUID, "arena" .. i)
        if g and not issecretvalue(g) then enemy[g] = true end
    end

    local DB = EDM.Database
    local segment = DB and DB.Data and DB.Data.currentSegment
    if not segment or not segment.actors then return nil, nil end

    local friendRows, enemyRows = {}, {}
    for guid, a in pairs(segment.actors) do
        if a and a.name and not a.isPet then
            local row = {
                name         = a.name,
                class        = a.class,
                damage       = a.damage or 0,
                healing      = a.healing or 0,
                deaths       = a.deaths or 0,
                kills        = 0,
                rating       = 0,
                ratingChange = 0,
                dps          = 0,
                hps          = 0,
            }
            if friendly[guid] then
                friendRows[#friendRows + 1] = row
            elseif enemy[guid] then
                enemyRows[#enemyRows + 1] = row
            end
        end
    end

    if #friendRows == 0 and #enemyRows == 0 then return nil, nil end
    return friendRows, enemyRows
end

--- Main collector: scoreboard first, segment fallback ---------------
local function CollectActors()
    local friendRows, enemyRows = CollectFromScoreboard()
    if not friendRows then
        friendRows, enemyRows = CollectFromSegment()
    end
    friendRows = friendRows or {}
    enemyRows  = enemyRows  or {}

    -- Combat duration
    local DB = EDM.Database
    local segment = DB and DB.Data and DB.Data.currentSegment
    local combatTime = 1
    if segment then
        if segment.startTime and segment.endTime and segment.endTime > segment.startTime then
            combatTime = segment.endTime - segment.startTime
        elseif segment.startTime then
            combatTime = GetTime() - segment.startTime
        end
    end
    if combatTime < 1 then combatTime = 1 end

    -- Calculate DPS/HPS
    for _, rows in ipairs({friendRows, enemyRows}) do
        for _, row in ipairs(rows) do
            row.dps = row.damage / combatTime
            row.hps = row.healing / combatTime
        end
    end

    local function sortDmg(a, b) return a.damage > b.damage end
    table.sort(friendRows, sortDmg)
    table.sort(enemyRows, sortDmg)

    return friendRows, enemyRows, combatTime
end

-- ════════════════════════════════════════════════════════════════════
--  Match history
-- ════════════════════════════════════════════════════════════════════

local function GetHistoryDB()
    if EDM.db and EDM.db.profile then
        EDM.db.profile.arenaHistory = EDM.db.profile.arenaHistory or {}
        return EDM.db.profile.arenaHistory
    end
    return nil
end

function AS:SaveMatch(matchData)
    local history = GetHistoryDB()
    if not history then return end

    -- Prevent duplicates (same timestamp within 5 seconds)
    if #history > 0 then
        local last = history[#history]
        if last.timestamp and matchData.timestamp
            and math.abs(last.timestamp - matchData.timestamp) < 5 then
            return
        end
    end

    history[#history + 1] = matchData

    -- Trim to MAX_HISTORY
    while #history > MAX_HISTORY do
        table.remove(history, 1)
    end
end

function AS:GetMatchCount()
    local history = GetHistoryDB()
    return history and #history or 0
end

function AS:GetMatch(index)
    local history = GetHistoryDB()
    if history and index >= 1 and index <= #history then
        return history[index]
    end
    return nil
end

-- ════════════════════════════════════════════════════════════════════
--  Row UI
-- ════════════════════════════════════════════════════════════════════

local function CreateScoreRow(parent, index, side)
    local colW = (WIN_W - 40) / 2 - 6
    local row = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    row:SetSize(colW, ROW_H)
    ApplyPillBackdrop(row, ROW_BG_TOP[1], ROW_BG_TOP[2], ROW_BG_TOP[3], ROW_BG_TOP[4],
                          ROW_BG_BOT[1], ROW_BG_BOT[2], ROW_BG_BOT[3], ROW_BG_BOT[4])

    local stripeCol = (side == "enemy") and FACTION_ENEMY or FACTION_FRIENDLY
    local stripe = row:CreateTexture(nil, "ARTWORK")
    stripe:SetPoint("TOPLEFT", 0, 0)
    stripe:SetPoint("BOTTOMLEFT", 0, 0)
    stripe:SetWidth(3)
    stripe:SetColorTexture(1, 1, 1, 1)
    EDM_SG(stripe, "VERTICAL", ACCENT_HOT[1], ACCENT_HOT[2], ACCENT_HOT[3], 0.6,
           stripeCol[1], stripeCol[2], stripeCol[3], 0.9)

    local name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    name:SetPoint("LEFT", 8, 0)
    name:SetWidth(120); name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    row.name = name

    local dmg = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    dmg:SetPoint("LEFT", 132, 0)
    dmg:SetWidth(75); dmg:SetJustifyH("RIGHT")
    dmg:SetTextColor(1.00, 0.55, 0.30, 1)
    row.dmg = dmg

    local heal = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    heal:SetPoint("LEFT", 210, 0)
    heal:SetWidth(75); heal:SetJustifyH("RIGHT")
    heal:SetTextColor(0.30, 1.00, 0.55, 1)
    row.heal = heal

    local misc = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    misc:SetPoint("RIGHT", -6, 0)
    misc:SetWidth(75); misc:SetJustifyH("RIGHT")
    misc:SetTextColor(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 1)
    row.misc = misc

    return row
end

local function PopulateRow(row, data)
    if not data then row:Hide(); return end
    local r, g, b = ClassColor(data.class)
    row.name:SetText(string.format("|cff%02x%02x%02x%s|r",
        r * 255, g * 255, b * 255, data.name))
    row.dmg:SetText(FormatNumber(data.damage) .. "  |cff808080" ..
        FormatNumber(math.floor(data.dps)) .. "/s|r")
    row.heal:SetText(FormatNumber(data.healing) .. "  |cff808080" ..
        FormatNumber(math.floor(data.hps)) .. "/s|r")

    local bits = {}
    if (data.deaths or 0) > 0 then
        bits[#bits + 1] = "|cffff4040\226\128\160" .. data.deaths .. "|r"
    end
    if (data.kills or 0) > 0 then
        bits[#bits + 1] = "|cffffff88k" .. data.kills .. "|r"
    end
    if (data.ratingChange or 0) ~= 0 then
        local rc = data.ratingChange
        local col = rc > 0 and "00ff66" or "ff4444"
        bits[#bits + 1] = string.format("|cff%s%+d|r", col, rc)
    end
    row.misc:SetText(table.concat(bits, " "))
    row:Show()
end

-- ════════════════════════════════════════════════════════════════════
--  Main frame
-- ════════════════════════════════════════════════════════════════════

local function MakeNavBtn(parent, text, w)
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(w or 60, 22)
    btn:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    btn:SetBackdropColor(0.15, 0.16, 0.20, 0.90)
    btn:SetBackdropBorderColor(ACCENT[1] * 0.5, ACCENT[2] * 0.5, ACCENT[3] * 0.5, 0.60)

    local lbl = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lbl:SetPoint("CENTER")
    lbl:SetText(text)
    lbl:SetTextColor(0.90, 0.92, 0.96, 1)
    btn._label = lbl

    btn:SetScript("OnEnter", function(self)
        self:SetBackdropColor(0.22, 0.24, 0.30, 0.95)
        self:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.80)
    end)
    btn:SetScript("OnLeave", function(self)
        self:SetBackdropColor(0.15, 0.16, 0.20, 0.90)
        self:SetBackdropBorderColor(ACCENT[1] * 0.5, ACCENT[2] * 0.5, ACCENT[3] * 0.5, 0.60)
    end)

    return btn
end

function AS:GetFrame()
    if self.frame then return self.frame end

    local f = CreateFrame("Frame", "EpicDamageMeterArenaSummary", UIParent, "BackdropTemplate")
    f:SetFrameStrata("DIALOG")
    f:SetSize(WIN_W, WIN_H)
    f:SetPoint("CENTER", 0, 40)
    f:SetMovable(true); f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    f:Hide()

    ApplyPillBackdrop(f, 0.08, 0.08, 0.11, 0.97, 0.02, 0.02, 0.04, 0.97)

    -- Top halo
    local halo = f:CreateTexture(nil, "BORDER")
    halo:SetPoint("TOPLEFT", 0, 0)
    halo:SetPoint("TOPRIGHT", 0, 0)
    halo:SetHeight(2)
    halo:SetColorTexture(1, 1, 1, 1)
    EDM_SG(halo, "HORIZONTAL", ACCENT_HOT[1], ACCENT_HOT[2], ACCENT_HOT[3], 0.9,
           ACCENT[1], ACCENT[2], ACCENT[3], 0.9)

    -- Title
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -12)
    title:SetText(L("Arena Summary"))
    title:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    f.title = title

    -- Subtitle (map, duration)
    local sub = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    sub:SetPoint("TOPLEFT", 16, -34)
    sub:SetTextColor(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 1)
    f.subtitle = sub

    -- Outcome badge (top center)
    -- On a ribbon (Textures/banner_*) where the tools are loaded; the text is
    -- made from the ribbon so it draws above it.
    local badgeParent = f
    if EDM.Tools and EDM.Tools.NewBanner then
        f.ribbon = EDM.Tools.NewBanner(f, "neutral", 30)
        f.ribbon:SetSize(250, 30)
        f.ribbon:SetPoint("TOP", 0, -8)
        badgeParent = f.ribbon
    end
    local badge = badgeParent:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    badge:SetPoint(badgeParent == f and "TOP" or "CENTER", 0, badgeParent == f and -14 or 0)
    f.badge = badge

    -- Close button
    local close = CreateFrame("Button", nil, f)
    close:SetSize(18, 18)
    close:SetPoint("TOPRIGHT", -8, -8)
    local xTxt = close:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    xTxt:SetAllPoints(); xTxt:SetText("x")
    xTxt:SetTextColor(0.85, 0.85, 0.90, 0.8)
    close:SetScript("OnClick", function() f:Hide() end)
    close:SetScript("OnEnter", function() xTxt:SetTextColor(1, 0.4, 0.4, 1) end)
    close:SetScript("OnLeave", function() xTxt:SetTextColor(0.85, 0.85, 0.90, 0.8) end)

    -- ── History navigation (top-right area) ──
    local navFrame = CreateFrame("Frame", nil, f)
    navFrame:SetSize(220, 24)
    navFrame:SetPoint("TOPRIGHT", -30, -10)

    local prevBtn = MakeNavBtn(navFrame, "< " .. L("Prev"), 55)
    prevBtn:SetPoint("LEFT", 0, 0)

    local navLabel = navFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    navLabel:SetPoint("LEFT", prevBtn, "RIGHT", 6, 0)
    navLabel:SetWidth(90); navLabel:SetJustifyH("CENTER")
    navLabel:SetTextColor(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 1)
    f.navLabel = navLabel

    local nextBtn = MakeNavBtn(navFrame, L("Next") .. " >", 55)
    nextBtn:SetPoint("LEFT", navLabel, "RIGHT", 6, 0)

    f.prevBtn = prevBtn
    f.nextBtn = nextBtn

    prevBtn:SetScript("OnClick", function()
        AS:NavigateHistory(-1)
    end)
    nextBtn:SetScript("OnClick", function()
        AS:NavigateHistory(1)
    end)

    -- ── Column headers ──
    local hdrY = -56
    local colW = (WIN_W - 40) / 2 - 6

    local friendHdr = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    friendHdr:SetPoint("TOPLEFT", 20, hdrY)
    friendHdr:SetText(L("Your Team"))
    friendHdr:SetTextColor(FACTION_FRIENDLY[1], FACTION_FRIENDLY[2], FACTION_FRIENDLY[3], 1)

    local enemyHdr = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    enemyHdr:SetPoint("TOPLEFT", 20 + colW + 12, hdrY)
    enemyHdr:SetText(L("Enemy Team"))
    enemyHdr:SetTextColor(FACTION_ENEMY[1], FACTION_ENEMY[2], FACTION_ENEMY[3], 1)

    local function ColumnLabels(baseX)
        local n = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        n:SetPoint("TOPLEFT", baseX + 8, hdrY - 18)
        n:SetText(L("Name")); n:SetTextColor(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 1)
        local d = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        d:SetPoint("TOPLEFT", baseX + 132, hdrY - 18)
        d:SetText(L("Damage")); d:SetTextColor(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 1)
        local h = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        h:SetPoint("TOPLEFT", baseX + 210, hdrY - 18)
        h:SetText(L("Healing")); h:SetTextColor(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 1)
    end
    ColumnLabels(20)
    ColumnLabels(20 + colW + 12)

    -- ── Score rows ──
    f.friendRows = {}
    f.enemyRows = {}
    local startY = hdrY - 38
    for i = 1, MAX_ROWS do
        local fr = CreateScoreRow(f, i, "friend")
        fr:SetPoint("TOPLEFT", 20, startY - (i - 1) * (ROW_H + 3))
        f.friendRows[i] = fr

        local er = CreateScoreRow(f, i, "enemy")
        er:SetPoint("TOPLEFT", 20 + colW + 12, startY - (i - 1) * (ROW_H + 3))
        f.enemyRows[i] = er
    end

    -- ── Footer ──
    local footer = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    footer:SetPoint("BOTTOMLEFT", 16, 14)
    footer:SetTextColor(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 1)
    f.footer = footer

    -- ── Data source label ──
    local srcLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    srcLabel:SetPoint("BOTTOMRIGHT", -16, 14)
    srcLabel:SetJustifyH("RIGHT")
    srcLabel:SetTextColor(0.45, 0.45, 0.50, 1)
    f.srcLabel = srcLabel

    self.frame = f
    return f
end

-- ════════════════════════════════════════════════════════════════════
--  Rendering
-- ════════════════════════════════════════════════════════════════════

--- Render a match data table (works for both live and saved matches)
function AS:RenderMatch(matchData)
    local f = self:GetFrame()
    if not matchData then return end

    -- Subtitle
    local mapName  = matchData.mapName or "Arena"
    local duration = matchData.duration or 0
    local mins     = math.floor(duration / 60)
    local secs     = math.floor(duration % 60)

    local subParts = { mapName, string.format("%dm %ds", mins, secs) }
    if matchData.date then subParts[#subParts + 1] = matchData.date end
    f.subtitle:SetText(table.concat(subParts, "  |cff555555/|r  "))

    -- Outcome badge
    local winner = matchData.winner
    local onRibbon = f.ribbon ~= nil
    if f.ribbon then f.ribbon:SetShown(winner == "WIN" or winner == "LOSS" or winner == "DRAW") end
    if winner == "WIN" then
        if onRibbon then f.ribbon:SetKind("victory") end
        f.badge:SetText(L("VICTORY"))
        if onRibbon then f.badge:SetTextColor(0.05, 0.09, 0.19, 1) else f.badge:SetTextColor(0.30, 1.00, 0.50, 1) end
    elseif winner == "LOSS" then
        if onRibbon then f.ribbon:SetKind("defeat") end
        f.badge:SetText(L("DEFEAT"))
        if onRibbon then f.badge:SetTextColor(1, 1, 1, 1) else f.badge:SetTextColor(1.00, 0.35, 0.35, 1) end
    elseif winner == "DRAW" then
        if onRibbon then f.ribbon:SetKind("neutral") end
        f.badge:SetText(L("DRAW")); f.badge:SetTextColor(0.90, 0.80, 0.20, 1)
    else
        f.badge:SetText("")
    end

    -- Populate rows
    local fTeam = matchData.friendTeam or {}
    local eTeam = matchData.enemyTeam  or {}
    local fDmg, fHeal, eDmg, eHeal = 0, 0, 0, 0

    for i = 1, MAX_ROWS do
        local fd = fTeam[i]
        PopulateRow(f.friendRows[i], fd)
        if fd then fDmg = fDmg + (fd.damage or 0); fHeal = fHeal + (fd.healing or 0) end

        local ed = eTeam[i]
        PopulateRow(f.enemyRows[i], ed)
        if ed then eDmg = eDmg + (ed.damage or 0); eHeal = eHeal + (ed.healing or 0) end
    end

    f.footer:SetText(string.format(
        "Team damage: |cffffaa66%s|r  vs  |cffffaa66%s|r    Team healing: |cff66ffaa%s|r  vs  |cff66ffaa%s|r",
        FormatNumber(fDmg), FormatNumber(eDmg),
        FormatNumber(fHeal), FormatNumber(eHeal)))

    -- Data source hint
    f.srcLabel:SetText(matchData.source or "")

    -- Nav state
    self:UpdateNav()
    f:Show()
end

--- Update history navigation buttons
function AS:UpdateNav()
    local f = self.frame
    if not f then return end

    local total = self:GetMatchCount()
    local idx = self._historyIdx  -- nil = live (latest)

    if idx then
        f.navLabel:SetText(string.format("%d / %d", idx, total))
        f.prevBtn:SetAlpha(idx > 1 and 1.0 or 0.35)
        f.nextBtn:SetAlpha(idx < total and 1.0 or 0.35)
    else
        f.navLabel:SetText(total > 0 and (total .. " saved") or "")
        f.prevBtn:SetAlpha(total > 0 and 1.0 or 0.35)
        f.nextBtn:SetAlpha(0.35)
    end
end

function AS:NavigateHistory(delta)
    local total = self:GetMatchCount()
    if total == 0 then return end

    local idx = self._historyIdx
    if not idx then
        -- Currently viewing live/latest — go back into history
        if delta < 0 then
            idx = total
        else
            return  -- already at newest
        end
    else
        idx = idx + delta
    end

    if idx < 1 then idx = 1 end
    if idx > total then
        -- Past the end = back to live
        self._historyIdx = nil
        -- Re-show the last live match if we have one
        local last = self:GetMatch(total)
        if last then self:RenderMatch(last) end
        return
    end

    self._historyIdx = idx
    local match = self:GetMatch(idx)
    if match then
        self:RenderMatch(match)
    end
end

-- ════════════════════════════════════════════════════════════════════
--  Public API
-- ════════════════════════════════════════════════════════════════════

--- Show a live snapshot (called from PVP_MATCH_COMPLETE) -----------
function AS:ShowSnapshot(meta)
    meta = meta or {}

    local friendRows, enemyRows, combatTime = CollectActors()

    local mapName = meta.mapName or (SafePCall(GetInstanceInfo) or "Arena")

    -- Detect data source
    local source = "Scoreboard"
    if #friendRows == 0 and #enemyRows == 0 then
        source = "No data"
    elseif friendRows[1] and (friendRows[1].rating or 0) == 0
       and enemyRows[1] and (enemyRows[1].rating or 0) == 0 then
        source = "Combat Log"
    end

    -- Build match data object
    local matchData = {
        timestamp  = time(),
        date       = date("%Y-%m-%d %H:%M"),
        mapName    = mapName,
        duration   = combatTime,
        winner     = meta.winner,
        friendTeam = friendRows,
        enemyTeam  = enemyRows,
        source     = source,
    }

    -- Save to history
    self:SaveMatch(matchData)

    -- Reset nav to "live" view and render
    self._historyIdx = nil
    self:RenderMatch(matchData)
end

--- Show a saved match by index ------------------------------------
function AS:ShowHistory(index)
    local match = self:GetMatch(index)
    if not match then return end
    self._historyIdx = index
    self:RenderMatch(match)
    self:GetFrame():Show()
end

--- Show the latest saved match (for re-viewing) -------------------
function AS:ShowLatest()
    local total = self:GetMatchCount()
    if total > 0 then
        self:ShowHistory(total)
    end
end

-- ════════════════════════════════════════════════════════════════════
--  Event handling
-- ════════════════════════════════════════════════════════════════════

local eventFrame
function AS:Initialize()
    local enabled = EDM.db and EDM.db.profile and EDM.db.profile.arenaSummary
        and EDM.db.profile.arenaSummary.enabled
    if enabled == false then return end

    if eventFrame then return end
    eventFrame = CreateFrame("Frame")
    -- Guarded: this runs in PvP, exactly where 12.0 protects RegisterEvent.
    if EDM.Utils and EDM.Utils.SafeRegisterEvents then
        EDM.Utils.SafeRegisterEvents(eventFrame, "PVP_MATCH_COMPLETE", "PLAYER_ENTERING_WORLD")
    else
        pcall(eventFrame.RegisterEvent, eventFrame, "PVP_MATCH_COMPLETE")
        pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_ENTERING_WORLD")
    end
    eventFrame._zoneType = nil

    eventFrame:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_ENTERING_WORLD" then
            local _, instType = SafePCall(IsInInstance)
            eventFrame._zoneType = instType
        elseif event == "PVP_MATCH_COMPLETE" then
            local _, instType = SafePCall(IsInInstance)
            if instType ~= "arena" then return end

            -- Determine winner
            local winner = nil
            local factionIdx = SafePCall(GetBattlefieldArenaFaction)
            local activeWinner = C_PvP and C_PvP.GetActiveMatchWinner
                and SafePCall(C_PvP.GetActiveMatchWinner)
            if factionIdx and activeWinner ~= nil then
                if activeWinner == factionIdx then winner = "WIN"
                elseif activeWinner == -1 then winner = "DRAW"
                else winner = "LOSS" end
            end

            local mapName = SafePCall(GetInstanceInfo) or "Arena"

            -- Short delay for scoreboard data to be fully available
            C_Timer.After(0.8, function()
                AS:ShowSnapshot({ winner = winner, mapName = mapName })
            end)
        end
    end)
end

-- Public test helper
function AS:Test()
    self:ShowSnapshot({ winner = "WIN", mapName = "Test Arena" })
end
