--[[
    EpicDamageMeter - Boss History
    A record of every boss attempt, kept across sessions and shared by all
    characters: kills and wipes, fastest kill, best group DPS, your own best,
    the recent attempts, and the best result of each player in a kill.

    How it is filled: ENCOUNTER_END says a boss attempt is over, but the meter
    finishes its books a moment later (on Retail it copies the fight out of the
    game's meter when combat drops). So the attempt is written once the fight's
    segment holds data and its totals have stopped changing.

    Clients that never fire ENCOUNTER_START / ENCOUNTER_END (Classic Era) record
    nothing here.
]]

local ADDON_NAME, EDM = ...

local Tools = EDM.Tools
if not Tools then return end
local Utils = EDM.Utils
local L = Tools.L

local BH = {}
EDM.BossHistory = BH

local MAX_ATTEMPTS = 30
local MAX_PLAYERS  = 40
local ROW_H        = 20
local LIST_ROWS    = 16
local WIDTH        = 620

local plain = Tools.Plain

local function Store()
    local g = EDM.db and EDM.db.global
    if not g then return nil end
    g.bossHistory = g.bossHistory or { version = 1, bosses = {} }
    return g.bossHistory
end

local function Data() return EDM.Database and EDM.Database.Data end
local function Fmt(v) return Utils.FormatNumber(v or 0) end

local function DifficultyName(id)
    if GetDifficultyInfo then
        local ok, name = pcall(GetDifficultyInfo, id)
        if ok and type(name) == "string" and name ~= "" then return name end
    end
    return "#" .. tostring(id or 0)
end

-- ── Recording ───────────────────────────────────────────────────────────────

-- The segment this attempt left behind: the newest one carrying the boss name.
local function FindSegment(name)
    local d = Data()
    for _, seg in ipairs(d and d.segments or {}) do
        if seg.bossName and name and seg.bossName == name then return seg end
    end
    return d and d.currentSegment or nil
end

local function Totals(seg)
    local dmg, heal = 0, 0
    for _, a in pairs(seg.actors or {}) do
        if not a.isEnemy and not a.owner then
            dmg = dmg + (a.damage or 0)
            heal = heal + (a.healing or 0)
        end
    end
    return dmg, heal
end

function BH:Record(att, seg)
    local store = Store()
    if not store or not seg then return end

    local elapsed = tonumber(tostring(seg.duration or 0)) or 0
    if elapsed <= 0 then elapsed = att.elapsed or 0 end
    if elapsed <= 0 then return end

    local key = tostring(att.difficultyId or 0) .. ":" .. tostring(att.encounterId or att.name)
    local boss = store.bosses[key]
    if not boss then
        boss = {
            name = att.name, difficultyId = att.difficultyId, instance = att.instance,
            kills = 0, wipes = 0, fastest = nil, fastestAt = nil, bestGroupDps = 0,
            bestOwnDps = 0, attempts = {}, best = {},
        }
        store.bosses[key] = boss
    end
    boss.name = att.name or boss.name
    boss.instance = att.instance or boss.instance
    boss.last = time()

    local totalDmg, totalHeal = Totals(seg)
    local groupDps = totalDmg / elapsed

    -- the players of this attempt, the strongest first
    local players = {}
    for _, a in pairs(seg.actors or {}) do
        if not a.isEnemy and not a.owner and ((a.damage or 0) > 0 or (a.healing or 0) > 0) then
            local nm = plain(a.name)
            if type(nm) == "string" then
                players[#players + 1] = { name = nm, c = a.class, d = a.damage or 0, h = a.healing or 0 }
            end
        end
    end
    table.sort(players, function(x, y) return (x.d + x.h) > (y.d + y.h) end)
    while #players > MAX_PLAYERS do table.remove(players) end

    local entry = {
        t = time(), success = att.success and true or false, elapsed = elapsed,
        dps = groupDps, size = att.groupSize or #players, players = players,
    }
    table.insert(boss.attempts, 1, entry)
    while #boss.attempts > MAX_ATTEMPTS do table.remove(boss.attempts) end

    if att.success then
        boss.kills = boss.kills + 1
        if not boss.fastest or elapsed < boss.fastest then
            boss.fastest, boss.fastestAt = elapsed, time()
        end
        if groupDps > (boss.bestGroupDps or 0) then boss.bestGroupDps = groupDps end

        local me = plain(UnitName("player"))
        for _, p in ipairs(players) do
            local b = boss.best[p.name]
            if not b then b = { c = p.c, dps = 0, hps = 0 }; boss.best[p.name] = b end
            local dps, hps = p.d / elapsed, p.h / elapsed
            if dps > b.dps then b.dps = dps; b.dpsAt = time() end
            if hps > b.hps then b.hps = hps; b.hpsAt = time() end
            b.c = p.c or b.c
            if p.name == me and dps > (boss.bestOwnDps or 0) then boss.bestOwnDps = dps end
        end
    else
        boss.wipes = boss.wipes + 1
    end
    if BH.frame and BH.frame:IsShown() then BH:Refresh() end
end

-- Wait for the meter to finish with the fight, then write it down once.
function BH:Await(att, tries)
    tries = (tries or 0) + 1
    if tries > 30 then return end
    local function again() C_Timer.After(2, function() BH:Await(att, tries) end) end

    if InCombatLockdown() then again() return end
    local seg = FindSegment(att.name)
    if not seg or not seg.actors or not next(seg.actors) then again() return end
    local dmg = Totals(seg)
    if dmg <= 0 then again() return end
    if att._lastDmg ~= dmg then att._lastDmg = dmg; again() return end   -- still changing

    local ok, err = pcall(BH.Record, BH, att, seg)
    if not ok and Utils.LogError then Utils.LogError("DATA", "BossHistory: " .. tostring(err)) end
end

-- ── Window ──────────────────────────────────────────────────────────────────

function BH:SortedBosses()
    local store = Store()
    local list = {}
    for key, b in pairs(store and store.bosses or {}) do
        list[#list + 1] = { key = key, boss = b }
    end
    table.sort(list, function(x, y) return (x.boss.last or 0) > (y.boss.last or 0) end)
    return list
end

local function NewListRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(ROW_H)
    row.hl = row:CreateTexture(nil, "HIGHLIGHT")
    row.hl:SetAllPoints()
    row.hl:SetColorTexture(1, 1, 1, 0.07)
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetColorTexture(0.95, 0.76, 0.30, 0.16)
    row.sel:Hide()
    row.name = row:CreateFontString(nil, "OVERLAY")
    Tools.SetFont(row.name, 10, "")
    row.name:SetPoint("LEFT", 8, 0)
    row.name:SetWidth(150)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.score = row:CreateFontString(nil, "OVERLAY")
    Tools.SetFont(row.score, 9, "")
    row.score:SetPoint("RIGHT", -6, 0)
    row.score:SetTextColor(0.6, 0.64, 0.74, 1)
    return row
end

function BH:Build()
    if self.frame then return self.frame end
    local f = Tools:NewWindow("BossHistory", "Boss History", WIDTH, 400, "tool_history")
    self.frame = f

    f.rows = {}
    for i = 1, LIST_ROWS do
        local row = NewListRow(f.body)
        row:SetPoint("TOPLEFT", 6, -8 - (i - 1) * ROW_H)
        row:SetWidth(210)
        row:SetScript("OnClick", function(r) BH.selected = r._key; BH:Refresh() end)
        row:Hide()
        f.rows[i] = row
    end

    f.divider = f.body:CreateTexture(nil, "ARTWORK")
    f.divider:SetWidth(1)
    f.divider:SetPoint("TOPLEFT", 222, -6)
    f.divider:SetPoint("BOTTOMLEFT", 222, 6)
    f.divider:SetColorTexture(1, 1, 1, 0.08)

    f.detail = f.body:CreateFontString(nil, "OVERLAY")
    Tools.SetFont(f.detail, 10, "")
    f.detail:SetPoint("TOPLEFT", 236, -8)
    f.detail:SetPoint("TOPRIGHT", -10, -8)
    f.detail:SetJustifyH("LEFT")
    f.detail:SetJustifyV("TOP")
    f.detail:SetSpacing(3)
    f.detail:SetWordWrap(true)
    f.detail:SetTextColor(0.9, 0.92, 0.96, 1)

    f.empty = Tools.NewEmpty(f.body, "empty_boss")
    f.empty:SetPoint("TOPLEFT", 14, -14)
    f.empty:SetPoint("TOPRIGHT", -14, -14)

    f:SetScript("OnShow", function() BH:Refresh() end)
    return f
end

local function AgoText(t)
    if not t then return "" end
    return date("%d.%m.%y %H:%M", t)
end

function BH:DetailText(boss)
    local out = {}
    out[#out + 1] = string.format("|cffffc233%s|r  |cff8890a0%s|r", boss.name or "?", DifficultyName(boss.difficultyId))
    if boss.instance then out[#out + 1] = "|cff8890a0" .. tostring(boss.instance) .. "|r" end
    out[#out + 1] = ""
    local G = Tools.Inline
    out[#out + 1] = string.format("%s %s: |cff55dd77%d|r   %s %s: |cffff6655%d|r",
        G("state_kill", 14), L("Kills"), boss.kills or 0, G("state_wipe", 14), L("Wipes"), boss.wipes or 0)
    if boss.fastest then
        out[#out + 1] = string.format("%s %s: %s  |cff8890a0%s|r", G("state_fastest", 14), L("Fastest kill"),
            Utils.FormatTime(boss.fastest), AgoText(boss.fastestAt))
    end
    if (boss.bestGroupDps or 0) > 0 then
        out[#out + 1] = string.format("%s %s: %s", G("state_bestdps", 14), L("Best group DPS"), Fmt(boss.bestGroupDps))
    end
    if (boss.bestOwnDps or 0) > 0 then
        out[#out + 1] = string.format("%s: %s", L("Your best DPS"), Fmt(boss.bestOwnDps))
    end

    -- the strongest results in a kill
    local top = {}
    for name, b in pairs(boss.best or {}) do top[#top + 1] = { name = name, b = b } end
    if #top > 0 then
        table.sort(top, function(x, y) return x.b.dps > y.b.dps end)
        out[#out + 1] = ""
        out[#out + 1] = "|cffffc233" .. L("Best damage") .. "|r"
        for i = 1, math.min(5, #top) do
            if top[i].b.dps > 0 then
                local r, g, bl = Tools.ClassColor(top[i].b.c)
                out[#out + 1] = string.format("|cff%02x%02x%02x%s|r  %s", r * 255, g * 255, bl * 255,
                    top[i].name, Fmt(top[i].b.dps))
            end
        end
        table.sort(top, function(x, y) return x.b.hps > y.b.hps end)
        if top[1].b.hps > 0 then
            out[#out + 1] = ""
            out[#out + 1] = "|cffffc233" .. L("Best healing") .. "|r"
            for i = 1, math.min(5, #top) do
                if top[i].b.hps > 0 then
                    local r, g, bl = Tools.ClassColor(top[i].b.c)
                    out[#out + 1] = string.format("|cff%02x%02x%02x%s|r  %s", r * 255, g * 255, bl * 255,
                        top[i].name, Fmt(top[i].b.hps))
                end
            end
        end
    end

    out[#out + 1] = ""
    out[#out + 1] = "|cffffc233" .. L("Recent attempts") .. "|r"
    for i = 1, math.min(8, #(boss.attempts or {})) do
        local a = boss.attempts[i]
        out[#out + 1] = string.format("%s %s  %s  %s  |cff8890a0%s/s|r",
            G(a.success and "state_kill" or "state_wipe", 12),
            a.success and ("|cff55dd77" .. L("Kill") .. "|r") or ("|cffff6655" .. L("Wipe") .. "|r"),
            Utils.FormatTime(a.elapsed or 0), AgoText(a.t), Fmt(a.dps))
    end
    return table.concat(out, "\n")
end

function BH:Refresh()
    local f = self.frame
    if not f or not f:IsShown() then return end
    local list = self:SortedBosses()

    if #list == 0 then
        for _, r in ipairs(f.rows) do r:Hide() end
        f.detail:SetText("")
        f.empty:SetText(L("No boss attempt has been recorded yet. Every boss attempt from now on is kept here."))
        f.empty:Show()
        f:SetHeight(26 + 150)
        return
    end
    f.empty:Hide()
    if not self.selected or not Store().bosses[self.selected] then self.selected = list[1].key end

    for i = 1, LIST_ROWS do
        local row = f.rows[i]
        local e = list[i]
        if e then
            row._key = e.key
            row.name:SetText(string.format("%s |cff8890a0%s|r", e.boss.name or "?", DifficultyName(e.boss.difficultyId)))
            row.score:SetText(string.format("%d/%d", e.boss.kills or 0, e.boss.wipes or 0))
            row.name:SetTextColor(0.93, 0.94, 0.97, 1)
            row.sel:SetShown(e.key == self.selected)
            row:Show()
        else
            row:Hide()
        end
    end
    f.detail:SetText(self:DetailText(Store().bosses[self.selected]))
    f:SetHeight(26 + 8 + LIST_ROWS * ROW_H + 14)
end

function BH:Toggle()
    local f = self:Build()
    if f:IsShown() then f:Hide() else f:Show() end
end

-- ── Events (registered at load) ─────────────────────────────────────────────

local ev = CreateFrame("Frame")
ev:RegisterEvent("ENCOUNTER_START")
ev:RegisterEvent("ENCOUNTER_END")
ev:SetScript("OnEvent", function(_, event, id, name, difficultyId, groupSize, success)
    if event == "ENCOUNTER_START" then
        BH.current = { startedAt = GetTime() }
        return
    end
    if issecretvalue and (issecretvalue(id) or issecretvalue(name)) then return end
    local started = BH.current and BH.current.startedAt
    BH.current = nil
    local instName = GetInstanceInfo and select(1, GetInstanceInfo()) or nil
    local att = {
        encounterId = id, name = name, difficultyId = difficultyId, groupSize = groupSize,
        success = (success == 1 or success == true), instance = plain(instName),
        elapsed = started and (GetTime() - started) or nil,
    }
    C_Timer.After(2, function() BH:Await(att, 0) end)
end)

Tools:Register({
    id = "history",
    name = "Boss History",
    icon = "tool_history",
    desc = "Every boss attempt, kept across sessions and characters: kills and wipes, fastest kill, best group DPS, your best, and the best result of each player.",
    slash = { "history", "bosses" },
    open = function() BH:Toggle() end,
})
