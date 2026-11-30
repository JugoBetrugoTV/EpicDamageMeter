--[[
    EpicDamageMeter - Spell Compare
    One player's spells next to the same spells of others: players of the same
    class in the same fight, or the same player in the fights before. Per spell
    the amount, how far above or below the first column the others are, and on
    hover the hits, average, crit rate and casts.

    The data is the recorded segments (actor.abilities), so it is as complete as
    the breakdown is: full on Classic and Forever, and on Retail what the meter's
    own spell lists gave when each fight ended.
]]

local ADDON_NAME, EDM = ...

local Tools = EDM.Tools
if not Tools then return end
local Utils = EDM.Utils
local L = Tools.L

local Cmp = {}
EDM.Compare = Cmp

local MAX_OTHERS = 3
local ROW_H      = 20
local POOL       = 40
local VISIBLE    = 16
local NAME_W     = 168
local COL_W      = 104
local HEAD_H     = 40

Cmp.mode   = "players"     -- "players" | "fights"
Cmp.metric = nil           -- "damage" | "healing", chosen from the player's role

local plain = Tools.Plain

local function Data() return EDM.Database and EDM.Database.Data end

-- The same segment convention the browser uses: -1 overall, 0 current, n the
-- n-th stored fight.
local function SegmentFor(idx)
    local d = Data()
    if not d then return nil end
    if idx == -1 then return d.overallSegment end
    if idx and idx > 0 then return d.segments and d.segments[idx] end
    return d.currentSegment
end

local function Duration(seg)
    local d = EDM.Database and EDM.Database:GetSegmentDuration(seg) or 0
    if not d or d <= 0 then d = 1 end
    return d
end

local function Fmt(v) return Utils.FormatNumber(v or 0) end

-- ── Choosing what to compare ────────────────────────────────────────────────

function Cmp:Resolve()
    local seg = SegmentFor(self.segIdx)
    if not seg or not seg.actors then return nil end
    local main = self.guid and seg.actors[self.guid]
    return seg, main
end

-- Columns: the first is the player, the rest what they are compared with.
function Cmp:Columns(seg, main)
    local cols = { { actor = main, seg = seg, label = main.name, class = main.class, main = true } }
    local metric = self.metric

    if self.mode == "fights" then
        local d = Data()
        local segs = d and d.segments or {}
        local base = (self.segIdx and self.segIdx > 0) and self.segIdx or 1
        for i = base + 1, #segs do
            local s = segs[i]
            local a = s and s.actors and s.actors[main.guid]
            if a and (a[metric] or 0) > 0 then
                cols[#cols + 1] = {
                    actor = a, seg = s, class = a.class,
                    label = EDM.Database:GetSegmentLabel(s, i),
                }
                if #cols > MAX_OTHERS then break end
            end
        end
    else
        local pool = {}
        for guid, a in pairs(seg.actors) do
            if guid ~= main.guid and not a.isEnemy and not a.owner
               and a.class == main.class and (a[metric] or 0) > 0 then
                pool[#pool + 1] = a
            end
        end
        table.sort(pool, function(x, y) return (x[metric] or 0) > (y[metric] or 0) end)
        for i = 1, math.min(MAX_OTHERS, #pool) do
            local a = pool[i]
            cols[#cols + 1] = { actor = a, seg = seg, class = a.class, label = a.name }
        end
    end
    return cols
end

function Cmp:Gather()
    local seg, main = self:Resolve()
    if not seg or not main then return nil end

    if not self.metric then
        self.metric = ((main.healing or 0) > (main.damage or 0)) and "healing" or "damage"
    end
    local metric = self.metric

    local cols = self:Columns(seg, main)
    for _, c in ipairs(cols) do c.duration = Duration(c.seg) end

    local rows = {}
    for id, ab in pairs(main.abilities or {}) do
        local v = ab[metric] or 0
        if v > 0 then
            local row = { id = id, name = ab.name, icon = ab.icon, vals = {}, abs = {} }
            for i, c in ipairs(cols) do
                local o = c.actor and c.actor.abilities and c.actor.abilities[id]
                row.abs[i] = o
                row.vals[i] = o and (o[metric] or 0) or nil
            end
            row.vals[1] = v
            rows[#rows + 1] = row
        end
    end
    table.sort(rows, function(a, b) return a.vals[1] > b.vals[1] end)
    return { seg = seg, main = main, metric = metric, cols = cols, rows = rows }
end

-- ── Window ──────────────────────────────────────────────────────────────────

local function NewRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(ROW_H)
    row:EnableMouse(true)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(1, 1, 1, 0)
    row.hl = row:CreateTexture(nil, "HIGHLIGHT")
    row.hl:SetAllPoints()
    row.hl:SetColorTexture(1, 1, 1, 0.07)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", 6, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    row.name = row:CreateFontString(nil, "OVERLAY")
    Tools.SetFont(row.name, 10, "")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
    row.name:SetWidth(NAME_W - 28)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.name:SetTextColor(0.93, 0.94, 0.97, 1)

    row.cells = {}
    for i = 1, MAX_OTHERS + 1 do
        local fs = row:CreateFontString(nil, "OVERLAY")
        Tools.SetFont(fs, 10, "")
        fs:SetPoint("LEFT", 8 + NAME_W + (i - 1) * COL_W, 0)
        fs:SetWidth(COL_W - 6)
        fs:SetJustifyH("RIGHT")
        fs:SetWordWrap(false)
        row.cells[i] = fs
    end
    return row
end

local function DiffText(v, base)
    if not v then return "|cff555a66-|r" end
    if not base or base <= 0 then return Fmt(v) end
    local pct = (v - base) / base * 100
    local col = pct >= 0 and "66dd88" or "ff6a5a"
    return string.format("%s |cff%s%+.0f%%|r", Fmt(v), col, pct)
end

function Cmp:Build()
    if self.frame then return self.frame end
    local width = 8 + NAME_W + (MAX_OTHERS + 1) * COL_W + 8
    local f = Tools:NewWindow("Compare", "Spell Compare", width, 200, "tool_compare")
    self.frame = f

    f.modeBtn = Tools.NewButton(f.body, "", 120)
    f.modeBtn:SetPoint("TOPLEFT", 8, -6)
    f.modeBtn:SetScript("OnClick", function()
        Cmp.mode = (Cmp.mode == "players") and "fights" or "players"
        Cmp.offset = 0
        Cmp:Refresh()
    end)

    f.metricBtn = Tools.NewButton(f.body, "", 90)
    f.metricBtn:SetPoint("LEFT", f.modeBtn, "RIGHT", 6, 0)
    f.metricBtn:SetScript("OnClick", function()
        Cmp.metric = (Cmp.metric == "healing") and "damage" or "healing"
        Cmp.offset = 0
        Cmp:Refresh()
    end)

    f.heads = {}
    for i = 1, MAX_OTHERS + 1 do
        local fs = f.body:CreateFontString(nil, "OVERLAY")
        Tools.SetFont(fs, 10, "OUTLINE")
        fs:SetPoint("TOPLEFT", 8 + NAME_W + (i - 1) * COL_W, -34)
        fs:SetWidth(COL_W - 6)
        fs:SetJustifyH("RIGHT")
        fs:SetWordWrap(false)
        f.heads[i] = fs
    end

    f.rule = f.body:CreateTexture(nil, "ARTWORK")
    f.rule:SetHeight(1)
    f.rule:SetPoint("TOPLEFT", 6, -HEAD_H - 14)
    f.rule:SetPoint("TOPRIGHT", -6, -HEAD_H - 14)
    f.rule:SetColorTexture(1, 1, 1, 0.10)

    f.rows = {}
    for i = 1, POOL do
        local row = NewRow(f.body)
        row:SetPoint("TOPLEFT", 0, -HEAD_H - 18 - (i - 1) * ROW_H)
        row:SetPoint("TOPRIGHT", 0, -HEAD_H - 18 - (i - 1) * ROW_H)
        row:SetScript("OnEnter", function(r) Cmp:Tooltip(r) end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row:Hide()
        f.rows[i] = row
    end

    f.note = f.body:CreateFontString(nil, "OVERLAY")
    Tools.SetFont(f.note, 9, "")
    f.note:SetPoint("BOTTOMLEFT", 10, 8)
    f.note:SetPoint("BOTTOMRIGHT", -10, 8)
    f.note:SetJustifyH("LEFT")
    f.note:SetTextColor(0.55, 0.60, 0.70, 1)

    f.empty = Tools.NewEmpty(f.body, "empty_group")
    f.empty:SetPoint("TOPLEFT", 14, -HEAD_H - 20)
    f.empty:SetPoint("TOPRIGHT", -14, -HEAD_H - 20)

    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        Cmp.offset = math.max(0, (Cmp.offset or 0) - delta)
        Cmp:Refresh()
    end)
    f:SetScript("OnShow", function() Cmp.offset = 0; Cmp:Refresh() end)
    return f
end

function Cmp:Refresh()
    local f = self.frame
    if not f or not f:IsShown() then return end
    local ok, info = pcall(self.Gather, self)
    if not ok then
        if Utils.LogError then Utils.LogError("UI", "Compare: " .. tostring(info)) end
        info = nil
    end
    self.info = info

    f.modeBtn.label:SetText(self.mode == "players" and L("Same class") or L("Other fights"))
    f.metricBtn.label:SetText(self.metric == "healing" and L("Healing") or L("Damage"))

    if not info then
        for _, h in ipairs(f.heads) do h:SetText("") end
        for _, r in ipairs(f.rows) do r:Hide() end
        f.empty:SetText(L("No data in this segment"))
        f.empty:Show()
        f.note:SetText("")
        f:SetHeight(HEAD_H + 18 + 120 + 36)
        return
    end

    local cols, rows = info.cols, info.rows
    for i = 1, MAX_OTHERS + 1 do
        local c = cols[i]
        local h = f.heads[i]
        if c then
            local r, g, b = Tools.ClassColor(c.class)
            h:SetText(c.label)
            h:SetTextColor(r, g, b, 1)
        else
            h:SetText("")
        end
    end

    local visible = math.min(#rows, VISIBLE)
    self.offset = math.min(self.offset or 0, math.max(0, #rows - visible))
    for i = 1, POOL do
        local row = f.rows[i]
        local d = (i <= visible) and rows[i + self.offset] or nil
        if d then
            row._data = d
            row.bg:SetColorTexture(1, 1, 1, (i % 2 == 0) and 0.035 or 0)
            row.icon:SetTexture(d.icon or 136243)
            row.name:SetText(d.name or "?")
            for k = 1, MAX_OTHERS + 1 do
                local cell = row.cells[k]
                if cols[k] then
                    if k == 1 then
                        cell:SetText(Fmt(d.vals[1]))
                        cell:SetTextColor(0.93, 0.94, 0.97, 1)
                    else
                        cell:SetText(DiffText(d.vals[k], d.vals[1]))
                        cell:SetTextColor(0.80, 0.84, 0.92, 1)
                    end
                else
                    cell:SetText("")
                end
            end
            row:Show()
        else
            row._data = nil
            row:Hide()
        end
    end

    if #rows == 0 then
        f.empty:SetText(L("No data in this segment"))
        f.empty:Show()
    else
        f.empty:Hide()
    end
    if #cols == 1 then
        f.note:SetText(self.mode == "players"
            and L("No other player of this class in this fight.")
            or L("No earlier fight with this player."))
    else
        f.note:SetText(L("The percentage is how far the others are above or below the first column."))
    end
    f:SetHeight(HEAD_H + 18 + math.max(visible, 3) * ROW_H + 36)
end

function Cmp:Tooltip(row)
    local d, info = row._data, self.info
    if not d or not info then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(d.name or "?", 1, 1, 1)
    local heal = info.metric == "healing"
    for i, c in ipairs(info.cols) do
        local ab = d.abs[i] or (i == 1 and info.main.abilities[d.id]) or nil
        local r, g, b = Tools.ClassColor(c.class)
        if ab then
            local v = ab[info.metric] or 0
            local parts = { Fmt(v), Fmt(v / c.duration) .. "/s" }
            local hits = heal and (ab.healingHits or 0) or (ab.damageHits or 0)
            if hits > 0 then
                parts[#parts + 1] = string.format("%d %s", hits, L("hits"))
                parts[#parts + 1] = string.format("%s %s", Fmt(v / hits), L("avg"))
                if heal then
                    parts[#parts + 1] = string.format("%.0f%% %s", (ab.healingCrits or 0) / hits * 100, L("crit"))
                else
                    local direct, crits, pct = EDM.Database.GetDamageCritStats(ab)
                    if direct > 0 then parts[#parts + 1] = string.format("%.0f%% %s", pct, L("crit")) end
                end
            end
            local cs = c.actor.castSpells and c.actor.castSpells[d.id]
            if cs and (cs.count or 0) > 0 then
                parts[#parts + 1] = string.format("%d %s", cs.count, L("casts"))
            end
            GameTooltip:AddDoubleLine(c.label, table.concat(parts, "  "), r, g, b, 0.9, 0.9, 0.9)
        else
            GameTooltip:AddDoubleLine(c.label, "-", r, g, b, 0.5, 0.5, 0.5)
        end
    end
    GameTooltip:Show()
end

-- ── Entry points ────────────────────────────────────────────────────────────

-- From the browser's button, or /edm compare: the browser's selected player in
-- the browser's segment when it is open, else yourself in the current fight.
function Cmp:Open(actor, segIdx)
    local bb = EDM.BreakdownBrowser
    if not actor and bb and bb.frame and bb.frame:IsShown() then
        actor = bb:GetSelectedActor()
        segIdx = bb.segmentIndex
    end
    local guid = actor and plain(actor.guid)
    if not guid or (actor._key and actor._key ~= guid) then
        local mine = plain(UnitGUID("player"))
        -- A live (not yet stored) browser list has no recorded abilities.
        guid = mine
    end
    self.guid = guid
    self.segIdx = segIdx or 0
    self.metric = nil
    self:Build():Show()
    self:Refresh()
end

function Cmp:Toggle()
    local f = self:Build()
    if f:IsShown() then f:Hide() else self:Open() end
end

Tools:Register({
    id = "compare",
    name = "Spell Compare",
    icon = "tool_compare",
    desc = "One player's spells next to the same spells of other players of the same class, or of the same player in earlier fights.",
    slash = { "compare", "cmp" },
    open = function() Cmp:Toggle() end,
})
