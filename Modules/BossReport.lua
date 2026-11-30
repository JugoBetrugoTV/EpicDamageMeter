--[[
    EpicDamageMeter - Boss Report
    One finished boss fight, read as a post-mortem: who took the damage, which
    spells it came from, what the enemies did, who interrupted and dispelled,
    and who died, when, and to what.

    Six pages over the recorded segment (the same page layout as the reference's
    encounter summary: damage taken, enemy spells, enemies, interrupts, dispels,
    deaths). It reads what the addon recorded, so on Retail -- where there is no
    combat log -- the pages that need one (spells, enemies, death detail) stay
    empty and say so; the totals the meter API provides (damage taken,
    interrupts, dispels) are there.

    Phases, emote text and the aura/chart pages of the reference are not here:
    the addon records none of that.
]]

local ADDON_NAME, EDM = ...

local Tools = EDM.Tools
if not Tools then return end
local Utils = EDM.Utils
local L = Tools.L

local BR = {}
EDM.BossReport = BR

local ROW_H   = 20
local POOL    = 40
local VISIBLE = 16
local WIDTH   = 470

local plain = Tools.Plain

local function Data() return EDM.Database and EDM.Database.Data end
local function Fmt(v) return Utils.FormatNumber(v or 0) end

local PAGES = {
    { id = "taken",      label = "Damage Taken" },
    { id = "spells",     label = "Damage By Spell" },
    { id = "enemies",    label = "Enemies" },
    { id = "interrupts", label = "Interrupts" },
    { id = "dispels",    label = "Dispels" },
    { id = "deaths",     label = "Deaths" },
}

-- ── Which fight ─────────────────────────────────────────────────────────────

-- Boss fights, newest first; every fight with data when there is no boss one.
function BR:FightList()
    local d = Data()
    local list, any = {}, {}
    for i, seg in ipairs(d and d.segments or {}) do
        local hasData = seg.actors and next(seg.actors) ~= nil
        if hasData then
            any[#any + 1] = seg
            if seg.bossName then list[#list + 1] = seg end
        end
    end
    if #list == 0 then list = any end
    return list
end

function BR:Segment()
    local list = self:FightList()
    self.count = #list
    if #list == 0 then return nil end
    self.pos = math.max(1, math.min(self.pos or 1, #list))
    return list[self.pos]
end

-- ── The pages ───────────────────────────────────────────────────────────────
-- Each returns rows: { name, class?, icon?, value, text, lines = tooltip lines }

local function SortDesc(rows)
    table.sort(rows, function(a, b) return (a.value or 0) > (b.value or 0) end)
    return rows
end

local function Top(tbl, key, n)
    local arr = {}
    for _, e in pairs(tbl or {}) do
        local v = e[key] or 0
        if v > 0 then arr[#arr + 1] = { name = e.name, v = v, icon = e.icon, extra = e } end
    end
    table.sort(arr, function(a, b) return a.v > b.v end)
    local out = {}
    for i = 1, math.min(n or 5, #arr) do out[i] = arr[i] end
    return out
end

local function Players(seg)
    local out = {}
    for _, a in pairs(seg.actors or {}) do
        if not a.isEnemy and not a.owner then out[#out + 1] = a end
    end
    return out
end

local builders = {}

builders.taken = function(seg)
    local rows, total = {}, 0
    for _, a in ipairs(Players(seg)) do
        local v = a.damageTaken or 0
        if v > 0 then
            total = total + v
            local lines = {}
            for _, s in ipairs(Top(a.damageTakenSpells, "damage", 5)) do
                lines[#lines + 1] = { s.name, Fmt(s.v) }
            end
            for _, s in ipairs(Top(a.sources, "damage", 3)) do
                lines[#lines + 1] = { "<- " .. tostring(s.name), Fmt(s.v) }
            end
            rows[#rows + 1] = { name = a.name, class = a.class, value = v, lines = lines }
        end
    end
    for _, r in ipairs(rows) do
        r.text = Fmt(r.value) .. string.format("  %.0f%%", total > 0 and r.value / total * 100 or 0)
    end
    return SortDesc(rows)
end

builders.spells = function(seg)
    local byId = {}
    for _, a in ipairs(Players(seg)) do
        for id, e in pairs(a.damageTakenSpells or {}) do
            local v = e.damage or 0
            if v > 0 then
                local r = byId[id]
                if not r then
                    r = { name = e.name, icon = e.icon, value = 0, who = {} }
                    byId[id] = r
                end
                r.value = r.value + v
                r.who[#r.who + 1] = { name = a.name, v = v }
            end
        end
    end
    local rows, total = {}, 0
    for _, r in pairs(byId) do rows[#rows + 1] = r; total = total + r.value end
    for _, r in ipairs(rows) do
        table.sort(r.who, function(a, b) return a.v > b.v end)
        r.lines = {}
        for i = 1, math.min(6, #r.who) do r.lines[i] = { r.who[i].name, Fmt(r.who[i].v) } end
        r.text = Fmt(r.value) .. string.format("  %.0f%%", total > 0 and r.value / total * 100 or 0)
    end
    return SortDesc(rows)
end

builders.enemies = function(seg)
    local rows = {}
    for _, a in pairs(seg.actors or {}) do
        if a.isEnemy then
            local took, did = a.damageTaken or 0, a.damage or 0
            if took > 0 or did > 0 then
                local lines = {}
                for _, s in ipairs(Top(a.sources, "damage", 6)) do
                    lines[#lines + 1] = { s.name, Fmt(s.v) }
                end
                rows[#rows + 1] = {
                    name = a.name, value = took,
                    text = string.format("%s  /  %s", Fmt(took), Fmt(did)), lines = lines,
                }
            end
        end
    end
    return SortDesc(rows)
end

local function CountPage(field, listField)
    return function(seg)
        local rows = {}
        for _, a in ipairs(Players(seg)) do
            local n = a[field] or 0
            if n > 0 then
                local lines = {}
                for _, s in ipairs(Top(a[listField], "count", 6)) do
                    local line = s.name
                    if s.extra and s.extra.removedSpell then line = line .. " (" .. tostring(s.extra.removedSpell) .. ")" end
                    lines[#lines + 1] = { line, tostring(s.v) }
                end
                rows[#rows + 1] = { name = a.name, class = a.class, value = n, text = tostring(n), lines = lines }
            end
        end
        return SortDesc(rows)
    end
end
builders.interrupts = CountPage("interrupts", "interruptSpells")
builders.dispels    = CountPage("dispels", "dispelSpells")

builders.deaths = function(seg)
    local rows = {}
    local start = tonumber(seg.startTimeWall)
    for _, a in ipairs(Players(seg)) do
        for _, e in ipairs(a.deathLog or {}) do
            local when = start and tonumber(e.timestamp) and (e.timestamp - start) or nil
            local lines = {}
            if e.spellName and e.spellName ~= "Unknown" then
                lines[#lines + 1] = { L("Killed by") .. ": " .. tostring(e.killerName or "?"), tostring(e.spellName) }
            end
            for _, h in ipairs(e.lastHits or {}) do
                local t = (when and h.t and start) and string.format("%+.1fs", h.t - e.timestamp) or ""
                lines[#lines + 1] = { string.format("%s %s", t, tostring(h.spell or "?")),
                    (h.isHeal and "+" or "-") .. Fmt(h.amount) }
            end
            local text = when and Utils.FormatTime(math.max(0, when)) or ""
            rows[#rows + 1] = {
                name = a.name, class = a.class, value = when and (100000 - when) or 0,
                text = text, lines = lines, order = when or 0,
            }
        end
    end
    -- earliest death first
    table.sort(rows, function(x, y) return (x.order or 0) < (y.order or 0) end)
    for i, r in ipairs(rows) do r.value = #rows - i + 1 end
    return rows
end

-- ── Window ──────────────────────────────────────────────────────────────────

local function NewRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(ROW_H)
    row:EnableMouse(true)
    row.fill = row:CreateTexture(nil, "BACKGROUND")
    row.fill:SetPoint("TOPLEFT", 2, -1)
    row.fill:SetPoint("BOTTOMLEFT", 2, 1)
    row.fill:SetColorTexture(1, 1, 1, 0.14)
    row.fill:SetWidth(1)
    row.hl = row:CreateTexture(nil, "HIGHLIGHT")
    row.hl:SetAllPoints()
    row.hl:SetColorTexture(1, 1, 1, 0.07)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", 6, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    row.name = row:CreateFontString(nil, "OVERLAY")
    Tools.SetFont(row.name, 10, "OUTLINE")
    row.name:SetPoint("LEFT", 26, 0)
    row.name:SetWidth(WIDTH - 190)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    row.text = row:CreateFontString(nil, "OVERLAY")
    Tools.SetFont(row.text, 10, "OUTLINE")
    row.text:SetPoint("RIGHT", -8, 0)
    row.text:SetWidth(150)
    row.text:SetJustifyH("RIGHT")
    row.text:SetTextColor(0.92, 0.94, 0.98, 1)
    return row
end

function BR:Build()
    if self.frame then return self.frame end
    local f = Tools:NewWindow("BossReport", "Boss Report", WIDTH, 300, "tool_boss")
    self.frame = f

    f.prev = Tools.NewButton(f.body, "<", 24)
    f.prev:SetPoint("TOPLEFT", 8, -6)
    f.prev:SetScript("OnClick", function() BR.pos = (BR.pos or 1) + 1; BR.offset = 0; BR:Refresh() end)
    f.next = Tools.NewButton(f.body, ">", 24)
    f.next:SetPoint("LEFT", f.prev, "RIGHT", 4, 0)
    f.next:SetScript("OnClick", function() BR.pos = math.max(1, (BR.pos or 1) - 1); BR.offset = 0; BR:Refresh() end)

    -- the fight's title sits on a ribbon: boss kill, defeat (wipe) or neutral
    f.banner = Tools.NewBanner(f.body, "neutral", 24)
    f.banner:SetPoint("LEFT", f.next, "RIGHT", 8, 0)
    f.banner:SetPoint("RIGHT", f.body, "RIGHT", -8, 0)
    f.head = f.banner:CreateFontString(nil, "OVERLAY")
    Tools.SetFont(f.head, 11, "OUTLINE")
    f.head:SetPoint("LEFT", f.banner, "LEFT", 30, 0)
    f.head:SetPoint("RIGHT", f.banner, "RIGHT", -26, 0)
    f.head:SetJustifyH("LEFT")
    f.head:SetWordWrap(false)

    f.tabs = {}
    local x = 8
    for i, page in ipairs(PAGES) do
        local b = Tools.NewButton(f.body, L(page.label), 74)
        b:SetHeight(20)
        b:SetPoint("TOPLEFT", x, -34)
        b:SetScript("OnClick", function() BR.page = page.id; BR.offset = 0; BR:Refresh() end)
        x = x + 76
        f.tabs[i] = b
    end

    f.rows = {}
    for i = 1, POOL do
        local row = NewRow(f.body)
        row:SetPoint("TOPLEFT", 0, -62 - (i - 1) * ROW_H)
        row:SetPoint("TOPRIGHT", 0, -62 - (i - 1) * ROW_H)
        row:SetScript("OnEnter", function(r) BR:Tooltip(r) end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row:Hide()
        f.rows[i] = row
    end

    f.empty = Tools.NewEmpty(f.body, "empty_boss")
    f.empty:SetPoint("TOPLEFT", 14, -66)
    f.empty:SetPoint("TOPRIGHT", -14, -66)

    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        BR.offset = math.max(0, (BR.offset or 0) - delta)
        BR:Refresh()
    end)
    f:SetScript("OnShow", function() BR.offset = 0; BR:Refresh() end)
    return f
end

function BR:Refresh()
    local f = self.frame
    if not f or not f:IsShown() then return end
    self.page = self.page or "taken"

    local seg = self:Segment()
    for i, page in ipairs(PAGES) do
        local b = f.tabs[i]
        if page.id == self.page then
            b:SetBackdropColor(0.30, 0.24, 0.10, 1)
            b:SetBackdropBorderColor(0.95, 0.76, 0.30, 0.9)
        else
            b:SetBackdropColor(0.16, 0.17, 0.22, 0.95)
            b:SetBackdropBorderColor(0.30, 0.33, 0.45, 0.8)
        end
    end

    if not seg then
        f.head:SetText("")
        for _, r in ipairs(f.rows) do r:Hide() end
        f.empty:SetText(L("No fight has been recorded yet."))
        f.empty:Show()
        f:SetHeight(62 + 130 + 20)
        return
    end

    local ok, rows = pcall(builders[self.page], seg)
    if not ok then
        if Utils.LogError then Utils.LogError("UI", "BossReport: " .. tostring(rows)) end
        rows = {}
    end
    self.rows = rows

    local title = seg.bossName or seg.enemy or seg.name or L("Fight")
    local dur = tonumber(tostring(seg.duration or 0)) or 0
    f.banner:SetKind(seg.success == true and "boss" or (seg.success == false and "defeat" or "neutral"))
    -- plain light text: it has to read on navy, dark red and graphite alike
    local result = seg.success == true and L("Kill") or (seg.success == false and L("Wipe") or "")
    f.head:SetText(string.format("|cffffc233%s|r  |cffffffff%s|r  |cffb8c0d0%s  (%d/%d)|r",
        tostring(title), result, dur > 0 and Utils.FormatTime(dur) or "", self.pos or 1, self.count or 1))

    local top = rows[1] and rows[1].value or 1
    if top <= 0 then top = 1 end
    local visible = math.min(#rows, VISIBLE)
    self.offset = math.min(self.offset or 0, math.max(0, #rows - visible))
    for i = 1, POOL do
        local row = f.rows[i]
        local d = (i <= visible) and rows[i + self.offset] or nil
        if d then
            row._d = d
            if d.class then
                local r, g, b = Tools.ClassColor(d.class)
                row.name:SetTextColor(r, g, b, 1)
                row.fill:SetVertexColor(r, g, b, 0.9)
            else
                row.name:SetTextColor(0.93, 0.94, 0.97, 1)
                row.fill:SetVertexColor(1, 1, 1, 0.9)
            end
            if d.icon then
                row.icon:SetTexture(d.icon)
                row.icon:Show()
                row.name:SetPoint("LEFT", 26, 0)
            else
                row.icon:Hide()
                row.name:SetPoint("LEFT", 8, 0)
            end
            row.name:SetText(d.name or "?")
            row.text:SetText(d.text or "")
            row.fill:SetWidth(math.max(1, (WIDTH - 4) * ((d.value or 0) / top)))
            row:Show()
        else
            row._d = nil
            row:Hide()
        end
    end

    if #rows == 0 then
        local key = self.page
        local msg = L("Nothing recorded for this page.")
        if not EDM.hasCombatLog and (key == "spells" or key == "enemies" or key == "deaths") then
            msg = L("This page needs the combat log, which addons cannot read on this client.")
        end
        f.empty:SetText(msg)
        f.empty:Show()
    else
        f.empty:Hide()
    end
    f:SetHeight(62 + math.max(visible, (#rows == 0) and 6 or 3) * ROW_H + 14)
end

function BR:Tooltip(row)
    local d = row._d
    if not d or not d.lines or #d.lines == 0 then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(d.name or "?", 1, 1, 1)
    for _, ln in ipairs(d.lines) do
        GameTooltip:AddDoubleLine(ln[1], ln[2], 0.75, 0.78, 0.85, 1, 1, 1)
    end
    GameTooltip:Show()
end

function BR:Toggle()
    local f = self:Build()
    if f:IsShown() then f:Hide() else self.pos = 1; f:Show() end
end

Tools:Register({
    id = "boss",
    name = "Boss Report",
    icon = "tool_boss",
    desc = "A finished boss fight as a post-mortem: damage taken and its spells, the enemies, interrupts, dispels and deaths.",
    slash = { "boss", "postmortem" },
    open = function() BR:Toggle() end,
})
