--[[
    EpicDamageMeter - Group Check
    Who in the group is ready: item level, repair, food, flask and (Retail) the
    Mythic+ score, for a party or a raid, with a one-click report of who is
    missing food or a flask.

    Where each value comes from:
      food / flask / eating  the helpful auras of the unit, read while out of
                             combat (see Data/Consumables.lua for what counts)
      item level, spec       the inspect interface, one unit at a time, only out
                             of combat and only while the window is open; or
                             what a groupmate's own copy of the addon sent
      repair                 your own gear directly; others only through that
                             message -- there is no inspect call for durability
      Mythic+ score          the game's rating summary for the unit (Retail)

    Nothing here runs unless the window is open, except answering and sending
    the small status message.
]]

local ADDON_NAME, EDM = ...

local Tools = EDM.Tools
if not Tools then return end
local Utils = EDM.Utils
local D = EDM.Consumables
local L = Tools.L

local GC = {}
EDM.GroupCheck = GC

local PREFIX        = "EDMGC1"
local ROW_H         = 18
local POOL          = 40
local VISIBLE_MAX   = 25
local INSPECT_EVERY = 6        -- seconds between inspect requests
local INSPECT_WAIT  = 12       -- give a request up to this long
local STALE         = 3600     -- seconds an inspected value is trusted
local SEND_EVERY    = 8        -- seconds between status messages

GC.cache = {}      -- guid -> { ilvl, spec, at }                 (inspect)
GC.comm  = {}      -- lowercased short name -> { ilvl, dur, ... }  (messages)

local function S()
    return Tools.Section("groupCheck", { first20 = true, autoReadyCheck = false, share = true })
end

local plain = Tools.Plain

local ROLE_ORDER = { TANK = 1, HEALER = 2, DAMAGER = 3, NONE = 4 }

-- ── Own values ──────────────────────────────────────────────────────────────

local function OwnDurability()
    if not GetInventoryItemDurability then return nil end
    local cur, max = 0, 0
    for slot = 1, 18 do
        local c, m = GetInventoryItemDurability(slot)
        if c and m and m > 0 then cur = cur + c; max = max + m end
    end
    if max == 0 then return nil end
    return math.floor(cur / max * 100 + 0.5)
end

local function OwnSpec()
    if GetSpecialization and GetSpecializationInfo then
        local idx = GetSpecialization()
        if idx then
            local id = GetSpecializationInfo(idx)
            if id and id > 0 then return id end
        end
    end
    return nil
end

local function MythicScore(unit)
    if not (C_PlayerInfo and C_PlayerInfo.GetPlayerMythicPlusRatingSummary) then return nil end
    local ok, sum = pcall(C_PlayerInfo.GetPlayerMythicPlusRatingSummary, unit)
    if not ok or type(sum) ~= "table" then return nil end
    local s = plain(sum.currentSeasonScore)
    if type(s) == "number" and s > 0 then return math.floor(s) end
    return nil
end

function GC:OwnData()
    local avg, equipped
    if GetAverageItemLevel then avg, equipped = GetAverageItemLevel() end
    return {
        ilvl = equipped or avg,
        dur = OwnDurability(),
        spec = OwnSpec(),
        mplus = MythicScore("player"),
    }
end

-- ── Auras ───────────────────────────────────────────────────────────────────

local function Better(cur, tier)
    return not cur or tier > cur.tier
end

-- Reads the unit's helpful auras into e.food / e.flask / e.eating. Not in
-- combat: group members' auras are protected there on current clients.
local function ScanAuras(unit, e)
    e.food, e.flask, e.eating = nil, nil, false
    local function visit(spellId, name, icon, points)
        if spellId == nil or name == nil then return end
        if issecretvalue and (issecretvalue(spellId) or issecretvalue(name)) then return end
        local kind, tier, ranked = D:Classify(spellId, name, points)
        if kind == "food" then
            if Better(e.food, tier) then e.food = { icon = icon, tier = tier, ranked = ranked } end
        elseif kind == "flask" then
            if Better(e.flask, tier) then e.flask = { icon = icon, tier = tier, ranked = ranked } end
        elseif kind == "eating" then
            e.eating = true
        end
    end

    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i = 1, 80 do
            local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
            if not ok or not a then break end
            if issecrettable and issecrettable(a) then break end
            visit(a.spellId, a.name, a.icon, a.points)
        end
    elseif UnitBuff then
        for i = 1, 40 do
            local name, icon, _, _, _, _, _, _, _, spellId = UnitBuff(unit, i)
            if not name then break end
            visit(spellId, name, icon, nil)
        end
    end
end

-- ── Inspect ─────────────────────────────────────────────────────────────────

local twoHand = { INVTYPE_2HWEAPON = true, INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true }

-- The average of the equipped slots: sixteen, the shirt left out, a two-hander
-- counting once. The game's own figure when it offers one for an inspected unit.
local function InspectItemLevel(unit)
    if C_PaperDollInfo and C_PaperDollInfo.GetInspectItemLevel then
        local ok, v = pcall(C_PaperDollInfo.GetInspectItemLevel, unit)
        v = ok and plain(v) or nil
        if type(v) == "number" and v > 0 then return v end
    end
    local detailed = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
    local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local total, count, missing = 0, 16, 0
    for slot = 1, 17 do
        if slot ~= 4 then
            local link = GetInventoryItemLink(unit, slot)
            if link then
                local lvl = detailed and detailed(link)
                local _, _, _, baseLvl, _, _, _, _, equipLoc
                if info then _, _, _, baseLvl, _, _, _, _, equipLoc = info(link) end
                lvl = lvl or baseLvl
                if lvl then total = total + lvl end
                if slot == 16 and equipLoc and twoHand[equipLoc] then
                    count = 15
                    break
                end
            else
                missing = missing + 1
                if missing > 2 then break end
            end
        end
    end
    if total > 0 then return total / count end
    return nil
end

local function InspectSpec(unit)
    local fn = GetInspectSpecialization
        or (C_SpecializationInfo and C_SpecializationInfo.GetInspectSpecialization)
    if not fn then return nil end
    local ok, id = pcall(fn, unit)
    id = ok and plain(id) or nil
    if type(id) == "number" and id > 0 then return id end
    return nil
end

function GC:Absorb(unit, guid)
    local c = self.cache[guid] or {}
    local ilvl = InspectItemLevel(unit)
    if ilvl and ilvl > 50 then c.ilvl = ilvl end
    local spec = InspectSpec(unit)
    if spec then c.spec = spec end
    c.at = time()
    self.cache[guid] = c
end

-- The next unit worth asking: no value yet, or an old one.
function GC:NextTarget()
    local units = Tools.GroupUnits()
    local n = #units
    if n == 0 then return nil end
    for _ = 1, n do
        self._rr = ((self._rr or 0) % n) + 1
        local unit = units[self._rr]
        if unit ~= "player" and plain(UnitExists(unit)) then
            local guid = UnitGUID(unit)
            guid = plain(guid)
            if guid and plain(UnitIsConnected(unit)) then
                local c = self.cache[guid]
                if not c or (c.at or 0) + STALE < time() then
                    return unit, guid
                end
            end
        end
    end
    return nil
end

function GC:InspectTick()
    if InCombatLockdown() then return end
    local cur = self.inspecting
    if cur then
        if GetTime() - cur.at < INSPECT_WAIT then return end
        self.inspecting = nil
    end
    if not (NotifyInspect and CanInspect) then return end
    local unit, guid = self:NextTarget()
    if not unit then return end
    local okCan, can = pcall(CanInspect, unit)
    if not okCan or not plain(can) or not can then return end
    self.inspecting = { guid = guid, unit = unit, at = GetTime() }
    pcall(NotifyInspect, unit)
end

function GC:OnInspectReady(guid)
    if guid == nil or (issecretvalue and issecretvalue(guid)) then return end
    local cur = self.inspecting
    if not cur or cur.guid ~= guid then return end
    self.inspecting = nil
    if InCombatLockdown() then return end
    local unit = cur.unit
    -- The item data arrives a little after the event: read it again as it does.
    local function read()
        if InCombatLockdown() then return end
        local g = plain(UnitGUID(unit))
        if g == guid then self:Absorb(unit, guid) end
    end
    read()
    C_Timer.After(1, read)
    C_Timer.After(3, read)
end

-- ── Messages between copies of the addon ────────────────────────────────────

local function ShortName(name)
    if type(name) ~= "string" then return nil end
    return (name:match("^([^%-]+)") or name):lower()
end

function GC:Broadcast(force)
    if not S().share then return end
    if InCombatLockdown() then return end
    local now = GetTime()
    if not force and self._sentAt and now - self._sentAt < SEND_EVERY then return end
    local channel = Tools.GroupChannel()
    if not channel then return end
    local d = self:OwnData()
    local msg = string.format("1|%d|%d|%d|%d",
        math.floor((d.ilvl or 0) + 0.5), d.dur or -1, d.spec or 0, d.mplus or 0)
    if C_ChatInfo and C_ChatInfo.SendAddonMessage then
        local ok = pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, channel)
        if ok then self._sentAt = now end
    end
end

function GC:OnMessage(prefix, text, sender)
    if prefix ~= PREFIX then return end
    if text == nil or sender == nil then return end
    if issecretvalue and (issecretvalue(text) or issecretvalue(sender)) then return end
    local key = ShortName(sender)
    if not key then return end
    if key == ShortName(UnitName("player")) then return end
    local v, ilvl, dur, spec, mp = text:match("^(%d+)|(%-?%d+)|(%-?%d+)|(%-?%d+)|(%-?%d+)$")
    if v ~= "1" then return end
    ilvl, dur, spec, mp = tonumber(ilvl), tonumber(dur), tonumber(spec), tonumber(mp)
    self.comm[key] = {
        ilvl = (ilvl and ilvl > 0) and ilvl or nil,
        dur = (dur and dur >= 0) and dur or nil,
        spec = (spec and spec > 0) and spec or nil,
        mplus = (mp and mp > 0) and mp or nil,
        at = time(),
    }
end

-- ── Collecting the roster ───────────────────────────────────────────────────

function GC:Collect()
    local units = Tools.GroupUnits()
    local limit = #units
    if S().first20 and IsInRaid() then
        local _, _, difficulty = GetInstanceInfo()
        if difficulty == 16 and limit > 20 then limit = 20 end
    end

    local rows = {}
    local scan = not InCombatLockdown()
    for i = 1, limit do
        local unit = units[i]
        if plain(UnitExists(unit)) then
            local guid = plain(UnitGUID(unit))
            if guid then
                local e = { unit = unit, guid = guid, index = i }
                e.name = UnitName(unit)
                local _, class, classId = UnitClass(unit)
                e.class, e.classId = plain(class), plain(classId) or 0
                local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit)
                e.role = plain(role) or "NONE"

                local data
                if unit == "player" or plain(UnitIsUnit(unit, "player")) == true then
                    data = self:OwnData()
                else
                    local c = self.cache[guid]
                    local m = self.comm[ShortName(plain(UnitName(unit))) or ""]
                    data = {
                        ilvl = (m and m.ilvl) or (c and c.ilvl),
                        dur = m and m.dur,
                        spec = (m and m.spec) or (c and c.spec),
                        mplus = (m and m.mplus) or (EDM.hasMythicPlus and MythicScore(unit)) or nil,
                    }
                end
                e.ilvl, e.dur, e.spec, e.mplus = data.ilvl, data.dur, data.spec, data.mplus
                if e.mplus == nil and EDM.hasMythicPlus and unit == "player" then e.mplus = MythicScore("player") end

                if scan then ScanAuras(unit, e) else e.paused = true end
                rows[#rows + 1] = e
            end
        end
    end

    table.sort(rows, function(a, b)
        local ra, rb = ROLE_ORDER[a.role] or 4, ROLE_ORDER[b.role] or 4
        if ra ~= rb then return ra < rb end
        if a.classId ~= b.classId then return a.classId < b.classId end
        return a.index < b.index
    end)
    return rows
end

-- ── Window ──────────────────────────────────────────────────────────────────

local COL = { role = 6, icon = 24, name = 44, ilvl = 190, dur = 236, food = 286, flask = 342, mplus = 398 }
local MISSING = Tools.Tex("state_missing")
local EATING  = Tools.Tex("state_eating")
local PAUSED  = Tools.Tex("state_paused")

local function NewRow(parent, i)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(ROW_H)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(1, 1, 1, 0)

    row.role = row:CreateTexture(nil, "ARTWORK")
    row.role:SetSize(14, 14)
    row.role:SetPoint("LEFT", COL.role, 0)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(14, 14)
    row.icon:SetPoint("LEFT", COL.icon, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    local function fs(x, w, justify)
        local f = row:CreateFontString(nil, "OVERLAY")
        Tools.SetFont(f, 10, "")
        f:SetPoint("LEFT", x, 0)
        f:SetWidth(w)
        f:SetJustifyH(justify or "LEFT")
        f:SetWordWrap(false)
        return f
    end
    row.name  = fs(COL.name, 140)
    row.ilvl  = fs(COL.ilvl, 40, "CENTER")
    row.dur   = fs(COL.dur, 40, "CENTER")
    row.mplus = fs(COL.mplus, 48, "CENTER")

    local function cell(x)
        local c = {}
        c.tex = row:CreateTexture(nil, "ARTWORK")
        c.tex:SetSize(14, 14)
        c.tex:SetPoint("LEFT", x, 0)
        c.txt = row:CreateFontString(nil, "OVERLAY")
        Tools.SetFont(c.txt, 10, "OUTLINE")
        c.txt:SetPoint("LEFT", c.tex, "RIGHT", 3, 0)
        return c
    end
    row.food, row.flask = cell(COL.food), cell(COL.flask)
    return row
end

local function SetCell(c, info, eating, paused)
    -- Status marks are the addon's own: the aura's icon when it is there,
    -- otherwise one of the state glyphs (the whole texture, not a cropped icon).
    if paused then
        c.tex:SetTexture(PAUSED); c.tex:SetTexCoord(0, 1, 0, 1); c.tex:SetAlpha(0.45)
        c.txt:SetText("")
        return
    end
    c.tex:SetAlpha(1)
    if info then
        c.tex:SetTexture(info.icon or MISSING)
        c.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        c.txt:SetText(info.ranked and tostring(info.tier) or "")
        c.txt:SetTextColor(1, 1, 1, 1)
    elseif eating then
        c.tex:SetTexture(EATING)
        c.tex:SetTexCoord(0, 1, 0, 1)
        c.txt:SetText("")
    else
        c.tex:SetTexture(MISSING)
        c.tex:SetTexCoord(0, 1, 0, 1)
        c.txt:SetText("")
    end
end

local function DurColor(p)
    if p >= 80 then return 0.45, 0.9, 0.5 end
    if p >= 40 then return 1, 0.82, 0.3 end
    return 1, 0.4, 0.35
end

function GC:Build()
    if self.frame then return self.frame end
    local showM = EDM.hasMythicPlus and true or false
    local width = showM and 462 or 404
    local f = Tools:NewWindow("GroupCheck", "Group Check", width, 160, "tool_check")
    self.frame = f

    -- header
    local head = CreateFrame("Frame", nil, f.body)
    head:SetHeight(16)
    head:SetPoint("TOPLEFT", 0, -4)
    head:SetPoint("TOPRIGHT", 0, -4)
    local function label(x, w, key, justify)
        local t = head:CreateFontString(nil, "OVERLAY")
        Tools.SetFont(t, 9, "OUTLINE")
        t:SetPoint("LEFT", x, 0)
        t:SetWidth(w)
        t:SetJustifyH(justify or "CENTER")
        t:SetTextColor(0.55, 0.60, 0.72, 1)
        t:SetText(L(key))
        return t
    end
    label(COL.name, 140, "PLAYER", "LEFT")
    -- a small picture beside each column name
    local function named(key, icon) return Tools.Inline(icon, 10) .. " " .. L(key) end
    local t
    t = label(COL.ilvl - 6, 52, "iLvl"); t:SetText(named("iLvl", "tool_ilvl"))
    t = label(COL.dur - 6, 52, "Repair"); t:SetText(named("Repair", "tool_repair"))
    t = label(COL.food - 4, 52, "Food"); t:SetText(named("Food", "tool_food"))
    t = label(COL.flask - 4, 52, "Flask"); t:SetText(named("Flask", "tool_flask"))
    if showM then label(COL.mplus, 48, "M+") end

    f.rows = {}
    for i = 1, POOL do
        local row = NewRow(f.body, i)
        row:SetPoint("TOPLEFT", 0, -22 - (i - 1) * ROW_H)
        row:SetPoint("TOPRIGHT", 0, -22 - (i - 1) * ROW_H)
        row:Hide()
        f.rows[i] = row
    end

    f.status = f.body:CreateFontString(nil, "OVERLAY")
    Tools.SetFont(f.status, 9, "")
    f.status:SetPoint("BOTTOMLEFT", 10, 10)
    f.status:SetTextColor(0.6, 0.64, 0.74, 1)

    f.reportBtn = Tools.NewButton(f.body, L("Report Missing"), 110)
    f.reportBtn:SetPoint("BOTTOMRIGHT", -10, 6)
    f.reportBtn:SetScript("OnClick", function() GC:Report() end)

    f.refreshBtn = Tools.NewButton(f.body, L("Refresh"), 80)
    f.refreshBtn:SetPoint("RIGHT", f.reportBtn, "LEFT", -6, 0)
    f.refreshBtn:SetScript("OnClick", function()
        GC:Broadcast(true)
        GC.cache = {}
        GC:Refresh()
    end)

    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        GC.offset = math.max(0, (GC.offset or 0) - delta)
        GC:Refresh()
    end)

    f:SetScript("OnShow", function()
        GC.offset = 0
        GC:Broadcast(true)
        GC:Refresh()
        GC._acc, GC._inspAcc = 0, INSPECT_EVERY - 1
    end)
    f:SetScript("OnHide", function() GC.inspecting = nil end)
    f:SetScript("OnUpdate", function(_, elapsed)
        GC._acc = (GC._acc or 0) + elapsed
        GC._inspAcc = (GC._inspAcc or 0) + elapsed
        if GC._acc >= 1 then
            GC._acc = 0
            GC:Refresh()
        end
        if GC._inspAcc >= INSPECT_EVERY then
            GC._inspAcc = 0
            GC:InspectTick()
        end
    end)
    return f
end

function GC:Refresh()
    local f = self.frame
    if not f or not f:IsShown() then return end
    local ok, rows = pcall(self.Collect, self)
    if not ok then
        if Utils.LogError then Utils.LogError("UI", "GroupCheck: " .. tostring(rows)) end
        return
    end
    self.last = rows

    local total = #rows
    local visible = math.min(total, VISIBLE_MAX)
    self.offset = math.min(self.offset or 0, math.max(0, total - visible))
    local anyPaused, missing = false, 0

    for i = 1, POOL do
        local row = f.rows[i]
        local e = (i <= visible) and rows[i + self.offset] or nil
        if e then
            local r, g, b = Tools.ClassColor(e.class)
            row.bg:SetColorTexture(r, g, b, (i % 2 == 0) and 0.10 or 0.05)
            Tools.SetRoleIcon(row.role, e.role)

            local specIcon
            if e.spec and GetSpecializationInfoByID then
                local ok2, _, _, _, icon = pcall(GetSpecializationInfoByID, e.spec)
                if ok2 then specIcon = icon end
            end
            if specIcon then
                row.icon:SetTexture(specIcon)
                row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            else
                row.icon:SetTexture(Utils.GetClassIcon and Utils.GetClassIcon(e.class) or nil)
                row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            end

            row.name:SetText(e.name)   -- may be a SecretValue: passed on, never tested
            row.name:SetTextColor(r, g, b, 1)
            row.ilvl:SetText(e.ilvl and tostring(math.floor(e.ilvl + 0.5)) or "")
            row.ilvl:SetTextColor(0.92, 0.94, 0.98, 1)
            if e.dur then
                row.dur:SetText(e.dur .. "%")
                row.dur:SetTextColor(DurColor(e.dur))
            else
                row.dur:SetText("")
            end
            row.mplus:SetText(e.mplus and tostring(e.mplus) or "")
            row.mplus:SetTextColor(1, 0.82, 0.3, 1)
            SetCell(row.food, e.food, e.eating, e.paused)
            SetCell(row.flask, e.flask, e.eating, e.paused)
            row:Show()
        else
            row:Hide()
        end
    end
    for _, e in ipairs(rows) do
        if e.paused then anyPaused = true
        elseif not e.food or not e.flask then missing = missing + 1 end
    end

    local height = 26 + 22 + visible * ROW_H + 38
    f:SetHeight(height)

    if anyPaused then
        f.status:SetText(L("Paused during combat."))
    elseif not IsInGroup() then
        f.status:SetText(L("Showing only you: you are not in a group."))
    elseif missing == 0 then
        f.status:SetText(L("Everyone has food and flask."))
    else
        f.status:SetText(string.format(L("%d without food or flask"), missing))
    end
end

-- ── Report ──────────────────────────────────────────────────────────────────

local function Send(text, channel)
    if channel then Utils.SendChatLine(text, channel) else print("|cffffc233EDM|r " .. text) end
end

-- Names in chunks that fit one chat line.
local function Chunks(prefix, names)
    local out, cur = {}, prefix
    for _, n in ipairs(names) do
        if #cur + #n + 1 > 230 and cur ~= prefix then
            out[#out + 1] = cur
            cur = prefix
        end
        cur = cur .. " " .. n
    end
    if cur ~= prefix then out[#out + 1] = cur end
    return out
end

function GC:Report()
    local rows = self.last or self:Collect()
    local noFood, noFlask = {}, {}
    for _, e in ipairs(rows) do
        local name = plain(e.name)
        if type(name) == "string" and not e.paused then
            if not e.food and not e.eating then noFood[#noFood + 1] = name end
            if not e.flask then noFlask[#noFlask + 1] = name end
        end
    end
    local channel = Tools.GroupChannel()
    if #noFood == 0 and #noFlask == 0 then
        Send(L("Everyone has food and flask."), nil)
        return
    end
    for _, line in ipairs(Chunks(L("No food:"), noFood)) do Send(line, channel) end
    for _, line in ipairs(Chunks(L("No flask:"), noFlask)) do Send(line, channel) end
end

-- ── Entry points ────────────────────────────────────────────────────────────

function GC:Show()
    local f = self:Build()
    f:Show()
end

function GC:Toggle()
    local f = self:Build()
    if f:IsShown() then f:Hide() else f:Show() end
end

-- ── Events ──────────────────────────────────────────────────────────────────

local ev = CreateFrame("Frame")
ev:RegisterEvent("INSPECT_READY")
ev:RegisterEvent("CHAT_MSG_ADDON")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("READY_CHECK")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(_, event, a, b, c, d)
    if event == "PLAYER_LOGIN" then
        if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
            pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
        end
    elseif event == "INSPECT_READY" then
        GC:OnInspectReady(a)
    elseif event == "CHAT_MSG_ADDON" then
        GC:OnMessage(a, b, d)
    elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_REGEN_ENABLED" then
        -- Tell the new member what we have; a short delay lets the roster settle.
        C_Timer.After(2, function() GC:Broadcast(false) end)
        if GC.frame and GC.frame:IsShown() then GC:Refresh() end
    elseif event == "READY_CHECK" then
        if S().autoReadyCheck then GC:Show() end
    end
end)

Tools:Register({
    id = "check",
    name = "Group Check",
    icon = "tool_check",
    desc = "Item level, repair, food and flask of everyone in the group, and the Mythic+ score.",
    slash = { "check", "gc", "ready" },
    open = function() GC:Toggle() end,
    options = {
        { label = "Open when a ready check starts",
          get = function() return S().autoReadyCheck end,
          set = function(v) S().autoReadyCheck = v and true or false end },
        { label = "Only check the first 20 players in Mythic raids",
          get = function() return S().first20 end,
          set = function(v) S().first20 = v and true or false end },
        { label = "Share my data with the group",
          tip = "Sends your item level, repair and spec to groupmates who also run the addon, so their list can show them.",
          get = function() return S().share end,
          set = function(v) S().share = v and true or false end },
    },
})
