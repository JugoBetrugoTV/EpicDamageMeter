--[[
    EpicDamageMeter – BreakdownBrowser ("Kampf-Analyse")
    Our own take on a full breakdown window — deliberately NOT a side-list
    browser. Layout:
      • title bar with class-colored player + mode accent line
      • horizontal PLAYER chips (click to inspect someone else)
      • horizontal SEGMENT chips (Overall / Current / past fights)
      • left:  spell table (# | icon | name | total | rate | %) with fill bars
      • right: insight panel — summary numbers (total, rate, activity %,
               biggest hit), top targets with mini bars, utility counters
    Opens on bar click. Spell rows: hover = rich tooltip, click = detail popup.
    All data comes from the CLEU database, matching the meter's segment.
]]

local ADDON_NAME, EDM = ...

EDM.BreakdownBrowser = {}
local BB = EDM.BreakdownBrowser

local Utils = EDM.Utils
local C = EDM.Constants

local function L(key)
    local t = _G.EpicDamageMeter_Locale
    return t and t[key]
end

-- The addon's own font (the brand face, or the locale's fallback), the same
-- one the meter windows use. This window alone used to hard-code the game
-- font, so it was the one place the default font did not reach.
local function SF(fs, size, flags)
    local path = EDM.GetLocaleFont and EDM.GetLocaleFont()
    if type(path) ~= "string" or path == "" then
        path = C.DEFAULT_FONT_PATH or STANDARD_TEXT_FONT
    end
    Utils.SafeSetFont(fs, path, size or 10, flags or "OUTLINE")
end

-- Layout
local W, H         = 840, 540
local CHIP_H       = 22
local ROW_H        = 21
local SPELL_ROWS   = 30      -- pre-created pool; visible count follows window height
local TARGET_ROWS  = 5
local RIGHT_W      = 280
local PAD          = 8
local ROWS_TOP     = 34 + (CHIP_H + 8) * 2 + 4 + 18   -- abs offset of first spell row

local WHITE8 = "Interface\\Buttons\\WHITE8X8"
local GOLD   = { 0.95, 0.78, 0.30 }

BB.mode = nil
BB.segmentIndex = 0
BB.selectedGUID = nil
BB.spellOffset = 0
BB.playerPage = 0
BB.segPage = 0

-- ────────────────────────────────────────────────────────────────────
local function GetSegment()
    local DB = EDM.Database
    if BB.segmentIndex == -1 then return DB.Data.overallSegment end
    if BB.segmentIndex and BB.segmentIndex > 0 then
        return DB.Data.segments and DB.Data.segments[BB.segmentIndex]
    end
    return DB.Data.currentSegment
end

local function GetDuration(segment)
    -- A live list has no database segment behind it: the fight's length is
    -- the meter session's own.
    if BB._liveMap and BB._liveDuration and BB._liveDuration > 0 then
        return BB._liveDuration
    end
    local d = EDM.Database:GetSegmentDuration(segment)
    if not d or d <= 0 then d = 1 end
    return d
end

-- ────────────────────────────────────────────────────────────────────
-- Live players (Retail)
--
-- There is no combat log on 12.0, so the database only receives a fight when
-- it ENDS (Core:SyncFromDamageMeter). While one is running, or when that copy
-- found nothing, the segment holds no players and the whole browser opened
-- empty: no player chips, no spells, no targets -- next to a meter window that
-- was showing the very same fight. The bars read the meter directly; this does
-- the same for the player row, so the browser has something to open on.
-- ────────────────────────────────────────────────────────────────────
local function MeterTypeFor(mode)
    local DMT = Enum and Enum.DamageMeterType
    if not DMT then return nil end
    local DM = C.DISPLAY_MODE
    if mode == DM.DAMAGE_DONE or mode == DM.DPS then return DMT.DamageDone or 0
    elseif mode == DM.HEALING_DONE or mode == DM.HPS then return DMT.HealingDone or 2
    elseif mode == DM.DAMAGE_TAKEN then return DMT.DamageTaken
    elseif mode == DM.ABSORBS then return DMT.Absorbs or 4
    elseif mode == DM.INTERRUPTS then return DMT.Interrupts or 5
    elseif mode == DM.DISPELS then return DMT.Dispels or 6
    end
    return nil
end

-- The detail window's session helpers read the session off an "instance". The
-- browser's chip can name a different segment than the window it was opened
-- from, so it hands them its own: Current / Overall by type, anything older
-- through the instance that has its stored session id.
local apiInstances = {}
function BB:ApiInstance()
    local DST = Enum and Enum.DamageMeterSessionType or {}
    local idx = self.segmentIndex
    if idx == -1 then
        apiInstances.overall = apiInstances.overall or { segmentIndex = -1, _blzSessionType = DST.Overall or 0 }
        return apiInstances.overall
    elseif idx == 0 then
        apiInstances.current = apiInstances.current or { segmentIndex = 0, _blzSessionType = DST.Current or 1 }
        return apiInstances.current
    end
    return self.instance
end

-- Per-mode data mapping: which actor field to rank by, where the row list
-- comes from, and how to render it.
--   key      : ability field (damage/healing/overhealing/absorbs) → spell rows
--   listFrom : alternate row source on the actor (sources/castSpells/…)
--   count    : rows are plain counters (no per-second column)
--   heal     : green accent + heal targets
local function GetModeInfo()
    local m  = BB.mode
    local DM = C.DISPLAY_MODE
    if m == DM.HEALING_DONE or m == DM.HPS then
        return { key = "healing", heal = true }
    elseif m == DM.OVERHEALING then
        return { key = "overhealing", heal = true, actorKey = "overhealing" }
    elseif m == DM.ABSORBS then
        return { key = "absorbs", heal = true, actorKey = "absorbs" }
    elseif m == DM.DAMAGE_TAKEN then
        return { actorKey = "damageTaken", listFrom = "sources", listKey = "damage" }
    elseif m == DM.AVOIDABLE_DAMAGE_TAKEN then
        return { actorKey = "avoidableDamageTaken", listFrom = "sources", listKey = "damage" }
    elseif m == DM.CASTS then
        return { actorKey = "casts", listFrom = "castSpells", count = true }
    elseif m == DM.INTERRUPTS then
        return { actorKey = "interrupts", listFrom = "interruptSpells", count = true }
    elseif m == DM.DISPELS then
        return { actorKey = "dispels", listFrom = "dispelSpells", count = true }
    elseif C.RESOURCE_MODE_POWER and C.RESOURCE_MODE_POWER[m] then
        return { actorKey = "_resourceType", listFrom = "resourceSpells", listKey = "amount",
                 resource = true, powerFilter = C.RESOURCE_MODE_POWER[m] }
    elseif m == DM.KILLING_BLOWS then
        return { actorKey = "killCount", count = true }
    elseif m == DM.ABSORBED_HEALING then
        return { key = "healDenied", heal = true }
    elseif m == DM.BUFF_UPTIME then
        return { actorKey = "buffUptime", listFrom = "buffUptimeSpells", listKey = "uptime",
                 time = true, includeReceived = true }
    elseif m == DM.DEBUFF_UPTIME then
        return { actorKey = "debuffUptime", listFrom = "debuffUptimeSpells", listKey = "uptime", time = true }
    elseif m == DM.VOIDZONE_DAMAGE then
        -- Each row IS one debuff, so there is no meaningful sub-spell list.
        return { actorKey = "damage" }
    elseif m == DM.DAMAGE_TAKEN_BY_SPELL then
        -- Each row IS one spell (aggregated view) — no per-spell sub-list.
        return { actorKey = "damage" }
    elseif m == DM.ENEMY_HEALING then
        return { actorKey = "enemyHealingDone", heal = true }
    elseif m == DM.OTHER_RESOURCES then
        return { actorKey = "otherResourceGain", resource = true }
    elseif m == DM.ALTERNATE_POWER then
        return { actorKey = "alternatePowerGain", resource = true }
    elseif m == DM.DEFENSIVE_COOLDOWNS then
        return { actorKey = "defensiveCooldowns", listFrom = "defensiveCdSpells", count = true }

    -- Modes that used to fall through to the damage view below. Landing in
    -- the `else` meant opening a bar in e.g. Potions showed that player's
    -- DAMAGE breakdown, with no hint that it was answering a different
    -- question than the one on screen.
    elseif m == DM.POTIONS then
        -- potionList is spellId -> count (a bare number, not a row table), so
        -- it is deliberately not wired as a sub-list here.
        return { actorKey = "potionsUsed", count = true }
    elseif m == DM.CC_BREAKS then
        return { actorKey = "ccBreaks", count = true }
    elseif m == DM.RESURRECTS then
        return { actorKey = "resurrects", count = true }
    elseif m == DM.DEATHS then
        return { actorKey = "deaths", count = true }
    elseif m == DM.FRIENDLY_FIRE then
        return { actorKey = "friendlyFire" }
    elseif m == DM.HEALING_TAKEN then
        return { actorKey = "healingTaken", heal = true }
    elseif m == DM.ENEMY_DAMAGE_TAKEN then
        return { actorKey = "enemyDamageTaken", listFrom = "sources", listKey = "damage" }
    elseif m == DM.THREAT then
        return { actorKey = "threat" }
    elseif m == DM.ACTIVITY then
        return { actorKey = "activeTime", time = true }
    else
        return { key = "damage" }
    end
end

local function IsHeal()
    local info = GetModeInfo()
    return info.heal or false
end

local function ActorValue(actor, info)
    info = info or GetModeInfo()
    if info.powerFilter ~= nil then
        return (actor.resourceByType and actor.resourceByType[info.powerFilter]) or 0
    end
    return actor[info.actorKey or info.key or "damage"] or 0
end

function BB:GetSelectedActor()
    if self._liveMap then
        return self.selectedGUID and self._liveMap[self.selectedGUID] or nil
    end
    local seg = GetSegment()
    return seg and seg.actors and self.selectedGUID and seg.actors[self.selectedGUID] or nil
end

-- The players of the segment's meter session, shaped like database actors
-- (name, class, guid and the field the current mode ranks by). nil when the
-- database path applies or the meter has nothing.
--
-- Every actor carries `_key`, a plain string the chips select by: a GUID can be
-- a SecretValue, which cannot be compared or used as a table key. `_apiGUID`
-- is set only when a plain GUID could be resolved; the source queries cannot
-- match on anything else.
function BB:BuildLiveActors(info)
    self._liveMap, self._liveDuration = nil, nil
    if not (EDM.useMeterAPI and C_DamageMeter and C_DamageMeter.GetCombatSessionFromType) then return nil end
    local idx = self.segmentIndex
    if idx ~= 0 and idx ~= -1 then return nil end
    local enumType = MeterTypeFor(self.mode)
    if enumType == nil then return nil end

    local DST = Enum and Enum.DamageMeterSessionType or {}
    local ok, session = pcall(C_DamageMeter.GetCombatSessionFromType,
        idx == -1 and (DST.Overall or 0) or (DST.Current or 1), enumType)
    if not ok or type(session) ~= "table" then return nil end
    if Utils.IsUnreadableTable(session) then return nil end
    local sources = session.combatSources
    if type(sources) ~= "table" then return nil end
    if Utils.IsUnreadableTable(sources) then return nil end
    if #sources == 0 then return nil end

    local field = info.actorKey or info.key or "damage"
    local list, map = {}, {}
    for i, s in ipairs(sources) do
        local actor = {
            name = s.name, guid = s.sourceGUID,
            -- Documented as never secret, which does not hold on Forever.
            class = not (issecretvalue and issecretvalue(s.classFilename)) and s.classFilename or nil,
            isLocalPlayer = not (issecretvalue and issecretvalue(s.isLocalPlayer)) and s.isLocalPlayer or nil,
            specIconID = not (issecretvalue and issecretvalue(s.specIconID)) and s.specIconID or nil,
            abilities = {}, deaths = 0, interrupts = 0, dispels = 0,
        }
        actor[field] = Utils.ResolveNumber(s.totalAmount) or 0

        local plainGUID
        if EDM.Core and EDM.Core.ResolveActorGUID then
            local okG, g = pcall(EDM.Core.ResolveActorGUID, EDM.Core, actor)
            if okG then plainGUID = g end
        end
        if plainGUID then actor.guid = plainGUID end

        local key
        if plainGUID then
            key = plainGUID
        elseif type(s.name) == "string" and not (issecretvalue and issecretvalue(s.name)) then
            key = "n:" .. s.name
        else
            key = "#" .. i
        end
        if map[key] then key = key .. "#" .. i end

        actor._key, actor._apiGUID = key, plainGUID
        list[#list + 1] = actor
        map[key] = actor
    end

    local dur = session.durationSeconds
    if dur ~= nil and not (issecretvalue and issecretvalue(dur)) then
        dur = tonumber(dur)
        if dur and dur > 0 then self._liveDuration = dur end
    end
    self._liveMap = map
    return list
end

-- ────────────────────────────────────────────────────────────────────
-- Widgets
-- ────────────────────────────────────────────────────────────────────
local CHIPS_PER_ROW = 8

local function CreateChip(parent)
    local c = CreateFrame("Button", nil, parent)
    c:SetHeight(CHIP_H)

    c.bg = c:CreateTexture(nil, "BACKGROUND")
    c.bg:SetAllPoints()
    c.bg:SetColorTexture(0.10, 0.11, 0.15, 0.9)

    c.underline = c:CreateTexture(nil, "ARTWORK")
    c.underline:SetHeight(2)
    c.underline:SetPoint("BOTTOMLEFT", 1, 1)
    c.underline:SetPoint("BOTTOMRIGHT", -1, 1)
    c.underline:SetColorTexture(1, 1, 1, 0)

    c.hl = c:CreateTexture(nil, "HIGHLIGHT")
    c.hl:SetAllPoints()
    c.hl:SetColorTexture(1, 1, 1, 0.07)

    c.icon = c:CreateTexture(nil, "OVERLAY")
    c.icon:SetSize(CHIP_H - 8, CHIP_H - 8)
    c.icon:SetPoint("LEFT", 4, 0)
    c.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    c.label = c:CreateFontString(nil, "OVERLAY")
    SF(c.label, 9)
    c.label:SetPoint("LEFT", c.icon, "RIGHT", 3, 0)
    c.label:SetPoint("RIGHT", c, "RIGHT", -4, 0)
    c.label:SetJustifyH("LEFT")
    c.label:SetWordWrap(false)

    c:Hide()
    return c
end

local function CreateSpellRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(ROW_H)

    row.zebra = row:CreateTexture(nil, "BACKGROUND")
    row.zebra:SetAllPoints()
    row.zebra:SetColorTexture(1, 1, 1, 0)

    row.fill = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.fill:SetPoint("TOPLEFT", 20, -1)
    row.fill:SetPoint("BOTTOMLEFT", 20, 1)
    row.fill:SetTexture(WHITE8)
    row.fill:SetWidth(1)

    row.hl = row:CreateTexture(nil, "HIGHLIGHT")
    row.hl:SetAllPoints()
    row.hl:SetColorTexture(1, 1, 1, 0.08)

    row.rank = row:CreateFontString(nil, "OVERLAY")
    SF(row.rank, 8)
    row.rank:SetPoint("LEFT", 2, 0)
    row.rank:SetWidth(16)
    row.rank:SetJustifyH("CENTER")
    row.rank:SetTextColor(0.55, 0.58, 0.66, 1)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ROW_H - 4, ROW_H - 4)
    row.icon:SetPoint("LEFT", 20, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    row.name = row:CreateFontString(nil, "OVERLAY")
    SF(row.name, 10)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
    row.name:SetPoint("RIGHT", row, "RIGHT", -152, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    row.amount = row:CreateFontString(nil, "OVERLAY")
    SF(row.amount, 10)
    row.amount:SetPoint("RIGHT", row, "RIGHT", -98, 0)
    row.amount:SetWidth(54)
    row.amount:SetJustifyH("RIGHT")

    row.ps = row:CreateFontString(nil, "OVERLAY")
    SF(row.ps, 10)
    row.ps:SetPoint("RIGHT", row, "RIGHT", -48, 0)
    row.ps:SetWidth(48)
    row.ps:SetJustifyH("RIGHT")

    row.pct = row:CreateFontString(nil, "OVERLAY")
    SF(row.pct, 9)
    row.pct:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.pct:SetWidth(42)   -- "100.0%" at this size is ~34px; 36 clipped it to "100..."
    row.pct:SetJustifyH("RIGHT")
    row.pct:SetTextColor(0.72, 0.74, 0.80, 1)

    row:Hide()
    return row
end

-- ────────────────────────────────────────────────────────────────────
function BB:Create()
    if self.frame then return end

    local f = CreateFrame("Frame", "EDMBreakdownBrowser", UIParent, "BackdropTemplate")
    f:SetSize(W, H)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:SetResizable(true)
    pcall(f.SetResizeBounds, f, 700, 400, 1500, 950)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:SetScript("OnSizeChanged", function()
        if f:IsShown() then BB:Refresh() end
    end)
    f:SetBackdrop({
        bgFile = WHITE8, edgeFile = WHITE8, edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    f:SetBackdropColor(0.05, 0.05, 0.07, 0.97)
    f:SetBackdropBorderColor(0.24, 0.27, 0.37, 0.9)
    f:Hide()
    tinsert(UISpecialFrames, "EDMBreakdownBrowser")

    -- Title bar (drag) with mode accent line
    local tb = CreateFrame("Frame", nil, f)
    tb:SetHeight(28)
    tb:SetPoint("TOPLEFT", 1, -1)
    tb:SetPoint("TOPRIGHT", -1, -1)
    tb:EnableMouse(true)
    tb:RegisterForDrag("LeftButton")
    tb:SetScript("OnDragStart", function() f:StartMoving() end)
    tb:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
    tb.bg = tb:CreateTexture(nil, "BACKGROUND")
    tb.bg:SetAllPoints()
    tb.bg:SetTexture(WHITE8)
    if _G.EDM_SG then _G.EDM_SG(tb.bg, "VERTICAL", 0.11, 0.11, 0.15, 0.98, 0.05, 0.05, 0.07, 0.98) end

    f.accent = tb:CreateTexture(nil, "OVERLAY")
    f.accent:SetHeight(2)
    f.accent:SetPoint("BOTTOMLEFT", 0, 0)
    f.accent:SetPoint("BOTTOMRIGHT", 0, 0)
    f.accent:SetTexture(WHITE8)

    f.playerIcon = tb:CreateTexture(nil, "ARTWORK")
    f.playerIcon:SetSize(18, 18)
    f.playerIcon:SetPoint("LEFT", 8, 0)
    f.playerIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    f.playerName = tb:CreateFontString(nil, "OVERLAY")
    SF(f.playerName, 12)
    f.playerName:SetPoint("LEFT", f.playerIcon, "RIGHT", 6, 0)

    f.modeTitle = tb:CreateFontString(nil, "OVERLAY")
    SF(f.modeTitle, 10)
    f.modeTitle:SetPoint("LEFT", f.playerName, "RIGHT", 10, 0)
    f.modeTitle:SetTextColor(0.60, 0.63, 0.72, 1)

    f.statsBtn = CreateFrame("Button", nil, tb)
    f.statsBtn:SetSize(50, 18)
    f.statsBtn:SetPoint("RIGHT", tb, "RIGHT", -28, 0)
    f.statsBtn.bg = f.statsBtn:CreateTexture(nil, "BACKGROUND")
    f.statsBtn.bg:SetAllPoints()
    f.statsBtn.bg:SetColorTexture(0.15, 0.17, 0.23, 0.9)
    f.statsBtn.t = f.statsBtn:CreateFontString(nil, "OVERLAY")
    SF(f.statsBtn.t, 9)
    f.statsBtn.t:SetPoint("CENTER")
    f.statsBtn.t:SetText(L("Stats") or "Stats")
    f.statsBtn.t:SetTextColor(0.8, 0.85, 0.95, 1)
    f.statsBtn:SetScript("OnClick", function()
        local actor = BB:GetSelectedActor()
        if actor and EDM.DetailWindow then EDM.DetailWindow:Show(actor, BB.instance) end
    end)

    -- Spell compare: this player's spells next to others' (Modules/Compare).
    f.compareBtn = CreateFrame("Button", nil, tb)
    f.compareBtn:SetSize(64, 18)
    f.compareBtn:SetPoint("RIGHT", f.statsBtn, "LEFT", -6, 0)
    f.compareBtn.bg = f.compareBtn:CreateTexture(nil, "BACKGROUND")
    f.compareBtn.bg:SetAllPoints()
    f.compareBtn.bg:SetColorTexture(0.15, 0.17, 0.23, 0.9)
    f.compareBtn.t = f.compareBtn:CreateFontString(nil, "OVERLAY")
    SF(f.compareBtn.t, 9)
    f.compareBtn.t:SetPoint("CENTER")
    f.compareBtn.t:SetText(L("Compare") or "Compare")
    f.compareBtn.t:SetTextColor(0.8, 0.85, 0.95, 1)
    f.compareBtn:SetScript("OnClick", function()
        local actor = BB:GetSelectedActor()
        if actor and EDM.Compare then EDM.Compare:Open(actor, BB.segmentIndex) end
    end)

    f.closeBtn = CreateFrame("Button", nil, tb)
    f.closeBtn:SetSize(20, 20)
    f.closeBtn:SetPoint("RIGHT", tb, "RIGHT", -4, 0)
    f.closeBtn.t = f.closeBtn:CreateFontString(nil, "OVERLAY")
    SF(f.closeBtn.t, 12)
    f.closeBtn.t:SetPoint("CENTER")
    f.closeBtn.t:SetText("x")
    f.closeBtn.t:SetTextColor(0.7, 0.7, 0.75, 1)
    f.closeBtn:SetScript("OnClick", function() f:Hide() end)
    f.closeBtn:SetScript("OnEnter", function(b) b.t:SetTextColor(1, 0.4, 0.4, 1) end)
    f.closeBtn:SetScript("OnLeave", function(b) b.t:SetTextColor(0.7, 0.7, 0.75, 1) end)

    -- Chip rows: players (y -32), segments (y -32-CHIP_H-4)
    f.playerChips = {}
    f.segChips = {}
    for i = 1, CHIPS_PER_ROW do
        local pc = CreateChip(f)
        pc:SetScript("OnClick", function(chip)
            if chip._guid then
                BB.selectedGUID = chip._guid
                BB.spellOffset = 0
                BB:Refresh()
            end
        end)
        f.playerChips[i] = pc

        local sc = CreateChip(f)
        sc.icon:Hide()
        sc.label:SetPoint("LEFT", sc, "LEFT", 6, 0)
        -- The fight's length sits apart at the right edge, so a long boss name
        -- is the part that gets cut -- not the one thing that tells two fights
        -- with the same name apart.
        sc.time = sc:CreateFontString(nil, "OVERLAY")
        SF(sc.time, 9)
        sc.time:SetPoint("RIGHT", sc, "RIGHT", -5, 0)
        sc.time:SetJustifyH("RIGHT")
        sc:SetScript("OnEnter", function(chip)
            if chip._fullLabel then
                GameTooltip:SetOwner(chip, "ANCHOR_BOTTOM")
                GameTooltip:AddLine(chip._fullLabel, 1, 1, 1)
                GameTooltip:Show()
            end
        end)
        sc:SetScript("OnLeave", function() GameTooltip:Hide() end)
        sc:SetScript("OnClick", function(chip)
            if chip._segIndex ~= nil then
                BB.segmentIndex = chip._segIndex
                BB.spellOffset = 0
                BB:Refresh()
            end
        end)
        f.segChips[i] = sc
    end

    -- Chip pagers (« ») for both rows
    local function MakePager(text, onClick)
        local b = CreateFrame("Button", nil, f)
        b:SetSize(18, CHIP_H)
        b.t = b:CreateFontString(nil, "OVERLAY")
        SF(b.t, 11)
        b.t:SetPoint("CENTER")
        b.t:SetText(text)
        b.t:SetTextColor(0.6, 0.65, 0.75, 1)
        b:SetScript("OnClick", onClick)
        b:SetScript("OnEnter", function(x) x.t:SetTextColor(1, 1, 1, 1) end)
        b:SetScript("OnLeave", function(x) x.t:SetTextColor(0.6, 0.65, 0.75, 1) end)
        return b
    end
    f.playerPrev = MakePager("<", function() BB.playerPage = math.max(0, BB.playerPage - 1); BB:Refresh() end)
    f.playerNext = MakePager(">", function() BB.playerPage = BB.playerPage + 1; BB:Refresh() end)
    f.segPrev    = MakePager("<", function() BB.segPage = math.max(0, BB.segPage - 1); BB:Refresh() end)
    f.segNext    = MakePager(">", function() BB.segPage = BB.segPage + 1; BB:Refresh() end)

    -- Section labels for the chip rows
    f.playersTag = f:CreateFontString(nil, "OVERLAY")
    SF(f.playersTag, 8)
    f.playersTag:SetPoint("TOPLEFT", PAD, -34)
    f.playersTag:SetTextColor(0.5, 0.53, 0.62, 1)

    f.segTag = f:CreateFontString(nil, "OVERLAY")
    SF(f.segTag, 8)
    f.segTag:SetPoint("TOPLEFT", PAD, -34 - CHIP_H - 8)
    f.segTag:SetTextColor(0.5, 0.53, 0.62, 1)

    -- ── Spell table (left) ──
    local topY = -(34 + (CHIP_H + 8) * 2 + 4)

    f.spellHead = CreateFrame("Frame", nil, f)
    f.spellHead:SetHeight(16)
    f.spellHead:SetPoint("TOPLEFT", PAD, topY)
    f.spellHead:SetPoint("TOPRIGHT", f, "TOPRIGHT", -(RIGHT_W + PAD * 2), topY)
    f.spellHead.name = f.spellHead:CreateFontString(nil, "OVERLAY")
    SF(f.spellHead.name, 9)
    f.spellHead.name:SetPoint("LEFT", 40, 0)
    f.spellHead.name:SetTextColor(0.55, 0.58, 0.68, 1)
    f.spellHead.amount = f.spellHead:CreateFontString(nil, "OVERLAY")
    SF(f.spellHead.amount, 9)
    f.spellHead.amount:SetPoint("RIGHT", -98, 0)
    f.spellHead.amount:SetTextColor(0.55, 0.58, 0.68, 1)
    f.spellHead.ps = f.spellHead:CreateFontString(nil, "OVERLAY")
    SF(f.spellHead.ps, 9)
    f.spellHead.ps:SetPoint("RIGHT", -48, 0)
    f.spellHead.ps:SetTextColor(0.55, 0.58, 0.68, 1)
    f.spellHead.pct = f.spellHead:CreateFontString(nil, "OVERLAY")
    SF(f.spellHead.pct, 9)
    f.spellHead.pct:SetPoint("RIGHT", -6, 0)
    f.spellHead.pct:SetText("%")
    f.spellHead.pct:SetTextColor(0.55, 0.58, 0.68, 1)
    f.spellHead.line = f.spellHead:CreateTexture(nil, "ARTWORK")
    f.spellHead.line:SetHeight(1)
    f.spellHead.line:SetPoint("BOTTOMLEFT", 0, 0)
    f.spellHead.line:SetPoint("BOTTOMRIGHT", 0, 0)
    f.spellHead.line:SetColorTexture(0.30, 0.33, 0.45, 0.5)

    -- What the table says when there is nothing to list, so an empty table is
    -- never just a blank area that looks like a broken window.
    f.emptyText = f:CreateFontString(nil, "OVERLAY")
    SF(f.emptyText, 11)
    f.emptyText:SetPoint("TOPLEFT", f.spellHead, "BOTTOMLEFT", 40, -28)
    f.emptyText:SetPoint("RIGHT", f.spellHead, "RIGHT", -20, 0)
    f.emptyText:SetJustifyH("LEFT")
    f.emptyText:SetTextColor(0.55, 0.58, 0.68, 1)
    f.emptyText:Hide()

    f.spellRows = {}
    for i = 1, SPELL_ROWS do
        local row = CreateSpellRow(f)
        row:SetPoint("TOPLEFT", PAD, topY - 16 - 2 - (i - 1) * ROW_H)
        row:SetPoint("RIGHT", f, "RIGHT", -(RIGHT_W + PAD * 2), 0)
        if i % 2 == 0 then row.zebra:SetColorTexture(1, 1, 1, 0.025) end
        row:SetScript("OnEnter", function(r)
            if not EDM.DetailWindow then return end
            EDM.DetailWindow.currentActor = BB:GetSelectedActor()
            if r._ability then
                EDM.DetailWindow:ShowSpellTooltip(r, r._ability, not IsHeal(), GetDuration(GetSegment()))
            elseif r._apiSpell then
                EDM.DetailWindow:ShowApiSpellTooltip(r, r._apiSpell, not IsHeal(), BB._apiTotal or 0, GetDuration(GetSegment()))
            end
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row:SetScript("OnClick", function(r)
            if r._ability and EDM.DetailWindow then
                EDM.DetailWindow.currentActor = BB:GetSelectedActor()
                EDM.DetailWindow:ShowSpellDetail(r._ability, not IsHeal(), GetDuration(GetSegment()))
            end
        end)
        f.spellRows[i] = row
    end

    -- ── Insight panel (right) ──
    local ip = CreateFrame("Frame", nil, f, "BackdropTemplate")
    ip:SetPoint("TOPRIGHT", -PAD, topY)
    ip:SetPoint("BOTTOMRIGHT", -PAD, PAD)
    ip:SetWidth(RIGHT_W)
    ip:SetBackdrop({ bgFile = WHITE8, edgeFile = WHITE8, edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 } })
    ip:SetBackdropColor(0.07, 0.07, 0.10, 0.9)
    ip:SetBackdropBorderColor(0.18, 0.20, 0.28, 0.7)
    f.insight = ip

    -- 2x2 summary cells
    ip.cells = {}
    for i = 1, 4 do
        local cell = CreateFrame("Frame", nil, ip)
        cell:SetSize((RIGHT_W - 24) / 2, 34)
        local col = (i - 1) % 2
        local rowI = math.floor((i - 1) / 2)
        cell:SetPoint("TOPLEFT", 8 + col * ((RIGHT_W - 24) / 2 + 8), -8 - rowI * 40)
        cell.k = cell:CreateFontString(nil, "OVERLAY")
        SF(cell.k, 8)
        cell.k:SetPoint("TOPLEFT", 0, 0)
        cell.k:SetTextColor(0.52, 0.55, 0.65, 1)
        cell.v = cell:CreateFontString(nil, "OVERLAY")
        SF(cell.v, 13)
        cell.v:SetPoint("TOPLEFT", 0, -12)
        cell.v:SetTextColor(0.95, 0.95, 0.98, 1)
        ip.cells[i] = cell
    end

    ip.tLabel = ip:CreateFontString(nil, "OVERLAY")
    SF(ip.tLabel, 9)
    ip.tLabel:SetPoint("TOPLEFT", 8, -94)
    ip.tLabel:SetTextColor(GOLD[1], GOLD[2], GOLD[3], 1)
    ip.tLine = ip:CreateTexture(nil, "ARTWORK")
    ip.tLine:SetHeight(1)
    ip.tLine:SetPoint("TOPLEFT", 8, -106)
    ip.tLine:SetPoint("TOPRIGHT", -8, -106)
    ip.tLine:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.25)

    ip.targets = {}
    for i = 1, TARGET_ROWS do
        local t = CreateFrame("Frame", nil, ip)
        t:SetHeight(ROW_H - 2)
        t:SetPoint("TOPLEFT", 8, -110 - (i - 1) * (ROW_H - 2))
        t:SetPoint("TOPRIGHT", -8, -110 - (i - 1) * (ROW_H - 2))
        t.fill = t:CreateTexture(nil, "BACKGROUND")
        t.fill:SetPoint("TOPLEFT", 0, -1)
        t.fill:SetPoint("BOTTOMLEFT", 0, 1)
        t.fill:SetTexture(WHITE8)
        t.fill:SetVertexColor(0.70, 0.48, 0.16, 0.40)
        t.fill:SetWidth(1)
        t.name = t:CreateFontString(nil, "OVERLAY")
        SF(t.name, 9)
        t.name:SetPoint("LEFT", 3, 0)
        t.name:SetPoint("RIGHT", t, "RIGHT", -84, 0)
        t.name:SetJustifyH("LEFT")
        t.name:SetWordWrap(false)
        t.name:SetTextColor(0.90, 0.91, 0.95, 1)
        t.val = t:CreateFontString(nil, "OVERLAY")
        SF(t.val, 9)
        t.val:SetPoint("RIGHT", t, "RIGHT", -40, 0)
        t.val:SetJustifyH("RIGHT")
        t.val:SetTextColor(0.95, 0.95, 0.98, 1)
        t.pct = t:CreateFontString(nil, "OVERLAY")
        SF(t.pct, 9)
        t.pct:SetPoint("RIGHT", t, "RIGHT", -2, 0)
        t.pct:SetJustifyH("RIGHT")
        t.pct:SetTextColor(0.70, 0.72, 0.78, 1)
        t:Hide()
        ip.targets[i] = t
    end

    ip.tEmpty = ip:CreateFontString(nil, "OVERLAY")
    SF(ip.tEmpty, 9)
    ip.tEmpty:SetPoint("TOPLEFT", 8, -112)
    ip.tEmpty:SetTextColor(0.45, 0.48, 0.56, 1)
    ip.tEmpty:SetText("\226\128\148")
    ip.tEmpty:Hide()

    -- Damage by school: a glyph and a share for each of the top four. Only
    -- where the database has schools (the combat log records them).
    ip.schools = {}
    for i = 1, 4 do
        local s = CreateFrame("Frame", nil, ip)
        s:SetSize(60, 16)
        s:SetPoint("BOTTOMLEFT", 8 + (i - 1) * 64, 32)
        s.tex = s:CreateTexture(nil, "ARTWORK")
        s.tex:SetSize(14, 14)
        s.tex:SetPoint("LEFT", 0, 0)
        s.text = s:CreateFontString(nil, "OVERLAY")
        SF(s.text, 9)
        s.text:SetPoint("LEFT", s.tex, "RIGHT", 3, 0)
        s.text:SetTextColor(0.80, 0.83, 0.90, 1)
        s:EnableMouse(true)
        s:SetScript("OnEnter", function(self)
            if self._mask and GetSchoolString then
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine(GetSchoolString(self._mask) or "?", 1, 1, 1)
                GameTooltip:Show()
            end
        end)
        s:SetScript("OnLeave", function() GameTooltip:Hide() end)
        s:Hide()
        ip.schools[i] = s
    end

    ip.utility = ip:CreateFontString(nil, "OVERLAY")
    SF(ip.utility, 9)
    ip.utility:SetPoint("BOTTOMLEFT", 8, 10)
    ip.utility:SetPoint("BOTTOMRIGHT", -8, 10)
    ip.utility:SetJustifyH("LEFT")
    ip.utility:SetTextColor(0.62, 0.65, 0.72, 1)

    -- Resize grip (bottom-right)
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    grip:SetFrameLevel(f:GetFrameLevel() + 10)
    grip.tex = grip:CreateTexture(nil, "OVERLAY")
    grip.tex:SetAllPoints()
    grip.tex:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
        BB:Refresh()
    end)

    -- Wheel scrolls spell list
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        BB.spellOffset = math.max(0, BB.spellOffset - delta)
        BB:Refresh()
    end)

    -- Live refresh for the current segment
    f:SetScript("OnUpdate", function(_, elapsed)
        BB._acc = (BB._acc or 0) + elapsed
        if BB._acc >= 1.0 then
            BB._acc = 0
            -- The running fight, and the overall list while it is fed live.
            if BB.segmentIndex == 0 or (BB.segmentIndex == -1 and BB._liveMap) then BB:Refresh() end
        end
    end)

    self.frame = f
end

-- ────────────────────────────────────────────────────────────────────
function BB:Refresh()
    if not self.frame or not self.frame:IsShown() then return end
    local f = self.frame
    local DB = EDM.Database
    local seg = GetSegment()
    local minfo = GetModeInfo()
    local heal = minfo.heal or false

    -- Players: the database segment, or -- on Retail, when that has none yet
    -- (a fight still running, or one whose copy found nothing) -- the meter's
    -- own session. Decided before the duration, which a live list takes from
    -- the session.
    local actors = seg and DB:GetSortedActors(seg, self.mode) or {}
    self._liveMap, self._liveDuration = nil, nil
    if #actors == 0 then
        local liveList = self:BuildLiveActors(minfo)
        if liveList then actors = liveList end
    end
    local live = self._liveMap ~= nil
    local duration = GetDuration(seg)

    -- Modes with no meaningful per-second rate (counters, resource totals, uptime)
    local noRate = minfo.count or minfo.resource or minfo.time
    -- How a single value is rendered in this mode
    local function fmtVal(v)
        if minfo.time then return Utils.FormatTime(v or 0) end
        if minfo.count then return tostring(v or 0) end
        return Utils.FormatNumber(v or 0)
    end

    -- Mode accent (orange = damage, green = heal, blue = counter, gold = resource, teal = uptime)
    if minfo.time then
        f.accent:SetVertexColor(0.35, 0.80, 0.80, 0.8)
    elseif heal then
        f.accent:SetVertexColor(0.30, 0.85, 0.45, 0.8)
    elseif minfo.resource then
        f.accent:SetVertexColor(1.00, 0.85, 0.35, 0.8)
    elseif minfo.count then
        f.accent:SetVertexColor(0.35, 0.60, 1.00, 0.8)
    else
        f.accent:SetVertexColor(1.00, 0.45, 0.20, 0.8)
    end
    local modeName = C.DISPLAY_MODE_NAMES[self.mode] or "Damage Done"
    f.modeTitle:SetText(L(modeName) or modeName)
    f.spellHead.name:SetText(L("Spell") or "Spell")
    f.spellHead.amount:SetText(L("Total") or "Total")
    if noRate then
        f.spellHead.ps:SetText("")
    else
        f.spellHead.ps:SetText(heal and "HPS" or "DPS")
    end

    -- ── player chips ──
    local valid = false
    for _, a in ipairs(actors) do
        if (a._key or a.guid) == self.selectedGUID then valid = true break end
    end
    if not valid then
        -- The bar that was clicked may carry a GUID we cannot use (a secret
        -- one). Find the same player by what is left: the local-player flag,
        -- or a readable name. Otherwise the top of the list.
        local pick
        if self._wantLocal or self._wantName then
            for _, a in ipairs(actors) do
                if (self._wantLocal and a.isLocalPlayer == true)
                   or (self._wantName and Utils.IsSameName(a.name, self._wantName)) then
                    pick = a
                    break
                end
            end
        end
        pick = pick or actors[1]
        self.selectedGUID = pick and (pick._key or pick.guid) or nil
    end
    self._wantLocal, self._wantName = nil, nil

    -- How many chips fit beside the row label and the pagers at the width the
    -- window has now. The window can be dragged narrower than it opens, and a
    -- fixed row of eight then ran out of the frame, the next-page arrow with it.
    local perRow = math.floor((f:GetWidth() - (PAD + 50 + 18) - 18 - PAD - 6) / 92)
    perRow = math.max(2, math.min(CHIPS_PER_ROW, perRow))

    local maxPage = math.max(0, math.ceil(#actors / perRow) - 1)
    self.playerPage = math.min(self.playerPage, maxPage)
    f.playersTag:SetText((L("Players") or "Players"):upper())
    f.playerPrev:SetPoint("TOPLEFT", PAD + 50, -32)
    f.playerNext:SetPoint("TOPLEFT", PAD + 50 + 18 + perRow * 92 + 4, -32)
    local showPager = #actors > perRow
    f.playerPrev:SetShown(showPager)
    f.playerNext:SetShown(showPager)
    for i = 1, CHIPS_PER_ROW do
        local chip = f.playerChips[i]
        local a = (i <= perRow) and actors[i + self.playerPage * perRow] or nil
        if a then
            chip._guid = a._key or a.guid
            chip:SetSize(90, CHIP_H)
            chip:ClearAllPoints()
            chip:SetPoint("TOPLEFT", PAD + 50 + 18 + (i - 1) * 92, -32)
            chip.icon:Show()
            chip.icon:SetTexture(Utils.GetClassIcon(a.class))
            local r, g, b = Utils.GetClassColor(a.class)
            chip.label:SetText(Utils.RemoveRealmName(a.name, a.guid) or "?")
            if (a._key or a.guid) == self.selectedGUID then
                chip.bg:SetColorTexture((r or 1) * 0.25, (g or 1) * 0.25, (b or 1) * 0.25, 0.95)
                chip.underline:SetColorTexture(r or 1, g or 1, b or 1, 1)
                chip.label:SetTextColor(1, 1, 1, 1)
            else
                chip.bg:SetColorTexture(0.10, 0.11, 0.15, 0.9)
                chip.underline:SetColorTexture(r or 1, g or 1, b or 1, 0.35)
                chip.label:SetTextColor(0.82, 0.84, 0.90, 1)
            end
            chip:Show()
        else
            chip:Hide()
        end
    end

    -- ── segment chips ──
    local entries = {}
    entries[#entries + 1] = { idx = -1, label = L("Overall") or "Overall" }
    entries[#entries + 1] = { idx = 0,  label = L("Current") or "Current" }
    local segs = DB.Data.segments or {}
    for i = 1, #segs do
        local s = segs[i]
        if s ~= DB.Data.currentSegment then
            -- Skip dead segments (no combat data at all) — they'd only show
            -- empty zeros when clicked.
            -- tonumber(tostring()) washes SecretValue taint (PvP arenas)
            local hasData = (tonumber(tostring(s.totalDamage or 0)) or 0) > 0
                or (tonumber(tostring(s.totalHealing or 0)) or 0) > 0
            if not hasData and s.actors then
                for _, a in pairs(s.actors) do
                    if (tonumber(tostring(a.damage or 0)) or 0) > 0
                       or (tonumber(tostring(a.healing or 0)) or 0) > 0 then hasData = true break end
                end
            end
            if hasData then
                entries[#entries + 1] = { idx = i, label = (DB.GetSegmentLabel and DB:GetSegmentLabel(s, i)) or s.name or ("#" .. i) }
            end
        end
    end
    local segMaxPage = math.max(0, math.ceil(#entries / perRow) - 1)
    self.segPage = math.min(self.segPage, segMaxPage)
    f.segTag:SetText((L("Segments") or "Segments"):upper())
    local segY = -32 - CHIP_H - 8
    f.segPrev:SetPoint("TOPLEFT", PAD + 50, segY)
    f.segNext:SetPoint("TOPLEFT", PAD + 50 + 18 + perRow * 92 + 4, segY)
    local showSegPager = #entries > perRow
    f.segPrev:SetShown(showSegPager)
    f.segNext:SetShown(showSegPager)
    for i = 1, CHIPS_PER_ROW do
        local chip = f.segChips[i]
        local e = (i <= perRow) and entries[i + self.segPage * perRow] or nil
        if e then
            chip._segIndex = e.idx
            chip:SetSize(90, CHIP_H)
            chip:ClearAllPoints()
            chip:SetPoint("TOPLEFT", PAD + 50 + 18 + (i - 1) * 92, segY)
            -- name and length apart (the label ends in " |cff8890a0<time>|r")
            local base, tm = e.label:match("^(.*) |cff8890a0([^|]*)|r$")
            chip._fullLabel = e.label
            chip.label:SetText(base or e.label)
            chip.time:SetText(tm or "")
            chip.time:SetTextColor(0.55, 0.60, 0.70, 1)
            chip.label:ClearAllPoints()
            chip.label:SetPoint("LEFT", chip, "LEFT", 6, 0)
            if tm and tm ~= "" then
                chip.label:SetPoint("RIGHT", chip.time, "LEFT", -4, 0)
            else
                chip.label:SetPoint("RIGHT", chip, "RIGHT", -4, 0)
            end
            if e.idx == self.segmentIndex then
                chip.bg:SetColorTexture(0.28, 0.23, 0.10, 0.95)
                chip.underline:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
                chip.label:SetTextColor(1, 0.95, 0.75, 1)
            else
                chip.bg:SetColorTexture(0.10, 0.11, 0.15, 0.9)
                chip.underline:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.20)
                chip.label:SetTextColor(0.80, 0.82, 0.88, 1)
            end
            chip:Show()
        else
            chip:Hide()
        end
    end

    -- ── header identity ──
    local actor = self:GetSelectedActor()
    if actor then
        f.playerIcon:SetTexture(Utils.GetClassIcon(actor.class))
        local r, g, b = Utils.GetClassColor(actor.class)
        f.playerName:SetText(Utils.RemoveRealmName(actor.name, actor.guid) or "?")
        f.playerName:SetTextColor(r or 1, g or 1, b or 1, 1)
    else
        f.playerName:SetText("—")
    end

    -- ── row table (spells / sources / counters, depending on mode) ──
    local info = GetModeInfo()
    local key = info.key
    local actorTotal = actor and ActorValue(actor, info) or 0

    -- Normalize every mode into rows of { name, icon, value, ps, _ability?, _apiSpell? }
    local rows = {}
    if actor then
        if key then
            -- ability-backed modes (damage/healing/overhealing/absorbs)
            if actor.abilities then
                for _, ab in pairs(actor.abilities) do
                    local v = ab[key] or 0
                    if v > 0 then
                        rows[#rows + 1] = { name = ab.name, icon = ab.icon, value = v, _ability = ab }
                    end
                end
            end
            -- Retail fallback: pull the spell list from the Blizzard API when
            -- CLEU couldn't record (damage and healing -- the API has no
            -- other per-spell views). The session is the one this window's
            -- chip names, not the one of the window it was opened from.
            if #rows == 0 and (key == "damage" or key == "healing") and EDM.useMeterAPI
               and EDM.DetailWindow and EDM.DetailWindow.GetSpellsFromAPI then
                EDM.DetailWindow.currentActor = actor
                EDM.DetailWindow.currentInstance = self:ApiInstance()
                EDM.DetailWindow.secretGUID = actor._apiGUID or EDM.DetailWindow.ResolveGUID(actor)
                local ok, list = pcall(EDM.DetailWindow.GetSpellsFromAPI, EDM.DetailWindow, actor, key == "damage")
                if ok and type(list) == "table" then
                    for _, sp in ipairs(list) do
                        local amt = Utils.ResolveNumber(sp.amount)
                        if amt and amt > 0 then
                            local ps = Utils.ResolveNumber(sp.perSecond)
                            rows[#rows + 1] = { name = sp.name, icon = sp.icon, value = amt,
                                ps = (ps and ps > 0) and ps or nil, _apiSpell = sp }
                        end
                    end
                end
            end
        elseif info.listFrom then
            local src = actor[info.listFrom]
            if src then
                for _, e in pairs(src) do
                    -- Per-power-type resource modes only include matching spells
                    if info.powerFilter == nil or e.powerType == info.powerFilter then
                        local v = info.count and (e.count or 0) or (e[info.listKey or "damage"] or 0)
                        if v > 0 then
                            rows[#rows + 1] = { name = e.name, icon = e.icon, value = v, _count = info.count }
                        end
                    end
                end
            end
            -- Buffs put on this actor by other players appear in the same
            -- list as "Spell [Caster]" rows, mirroring the reference.
            if info.includeReceived and actor.receivedBuffs then
                for _, e in pairs(actor.receivedBuffs) do
                    local v = e.uptime or 0
                    if v > 0 then
                        rows[#rows + 1] = { name = (e.name or "?") .. " [" .. (e.caster or "?") .. "]",
                                            icon = e.icon, value = v }
                    end
                end
            end
        end
    end
    table.sort(rows, function(a, b) return a.value > b.value end)
    self._apiTotal = actorTotal

    local count = #rows
    if count == 0 then
        local msg
        if actor and live and EDM.Core and EDM.Core.inCombat then
            msg = L("Spell data unavailable during combat") or "Spell data unavailable during combat"
        else
            msg = L("No data in this segment") or "No data in this segment"
        end
        f.emptyText:SetText(msg)
        f.emptyText:Show()
    else
        f.emptyText:Hide()
    end
    -- Visible row count follows the window height (resizable window)
    local visible = math.min(SPELL_ROWS, math.max(6, math.floor((f:GetHeight() - ROWS_TOP - 10) / ROW_H)))
    self.spellOffset = math.min(self.spellOffset, math.max(0, count - visible))
    local topV = rows[1] and rows[1].value or 1
    if topV <= 0 then topV = 1 end
    local fillR, fillG, fillB = 0.55, 0.16, 0.13
    if info.heal then fillR, fillG, fillB = 0.14, 0.42, 0.20 end
    for i = 1, SPELL_ROWS do
        local row = f.spellRows[i]
        local idx = i + self.spellOffset
        local r = (i <= visible) and rows[idx] or nil
        if r then
            local v = r.value
            row._ability = r._ability
            row._apiSpell = r._apiSpell
            row.rank:SetText(idx)
            row.icon:SetTexture(r.icon or 136243)
            row.name:SetText(r.name or "?")
            row.name:SetTextColor(0.93, 0.94, 0.97, 1)
            row.amount:SetText(fmtVal(v))
            if noRate then
                row.ps:SetText("")
            else
                row.ps:SetText(Utils.FormatNumber(r.ps or (v / duration)))
            end
            row.ps:SetTextColor(0.75, 0.82, 0.95, 1)
            -- Uptime rows are a share of the FIGHT, not of this actor's other
            -- auras: the same rule the bars and the bar tooltip follow since
            -- 2.24.0. This spot was missed then, so the identical number read
            -- differently depending on where you looked at it.
            if info.time then
                local upct = duration > 0 and (v / duration * 100) or 0
                if upct > 100 then upct = 100 end
                row.pct:SetText(string.format("%.1f%%", upct))
            else
                row.pct:SetText(actorTotal > 0 and string.format("%.1f%%", v / actorTotal * 100) or "")
            end
            row.fill:SetVertexColor(fillR, fillG, fillB, 0.55)
            row.fill:SetWidth(math.max(1, (row:GetWidth() - 22) * (v / topV)))
            row:Show()
        else
            row._ability = nil
            row._apiSpell = nil
            row:Hide()
        end
    end

    -- ── insight panel ──
    local ip = f.insight
    local total = actorTotal
    local rate = total / duration
    local actPct
    do
        local at = heal and (actor and actor.activeTimeHeal or 0) or (actor and actor.activeTime or 0)
        if at and at > 0 and duration > 0 then
            actPct = math.min(100, at / duration * 100)
        end
    end
    local maxHit, maxHitName = 0, nil
    if actor and actor.abilities then
        for _, ab in pairs(actor.abilities) do
            local m = heal and 0 or (ab.damageMax or 0)
            if m > maxHit then maxHit = m; maxHitName = ab.name end
        end
    end

    ip.cells[1].k:SetText((L("Total") or "Total"):upper())
    ip.cells[1].v:SetText(fmtVal(total))
    if noRate then
        ip.cells[2].k:SetText("")
        ip.cells[2].v:SetText("—")
    else
        ip.cells[2].k:SetText(heal and "HPS" or "DPS")
        ip.cells[2].v:SetText(Utils.FormatNumber(rate))
    end
    ip.cells[3].k:SetText((L("active") or "active"):upper())
    ip.cells[3].v:SetText(actPct and string.format("%d%%", math.floor(actPct + 0.5)) or "—")
    ip.cells[4].k:SetText((L("Max Hit") or "Max Hit"):upper())
    ip.cells[4].v:SetText(maxHit > 0 and Utils.FormatNumber(maxHit) or "—")

    -- targets
    ip.tLabel:SetText(L("Targets") or "Targets")
    local targets, grand = {}, 0
    -- Target records only carry damage/healing — counter and taken modes
    -- fall back to the matching pool.
    local tkey = heal and "healing" or "damage"
    if actor and actor.targets then
        for _, t in pairs(actor.targets) do
            local v = t[tkey] or 0
            if v > 0 then targets[#targets + 1] = { name = t.name, v = v }; grand = grand + v end
        end
        table.sort(targets, function(a, b) return a.v > b.v end)
    end
    -- Retail: no CLEU targets — invert the Blizzard meter's EnemyDamageTaken
    -- view instead (damage mode only; the API has no heal-target data).
    if #targets == 0 and not heal and EDM.useMeterAPI and actor
       and EDM.DetailWindow and EDM.DetailWindow.GetTargetsFromAPI then
        EDM.DetailWindow.currentInstance = self:ApiInstance()
        EDM.DetailWindow.secretGUID = actor._apiGUID or EDM.DetailWindow.ResolveGUID(actor)
        local okT, api = pcall(EDM.DetailWindow.GetTargetsFromAPI, EDM.DetailWindow, actor)
        if okT and api then
            for _, t in ipairs(api) do
                local v = t.damage or 0
                if v > 0 then
                    targets[#targets + 1] = { name = t.name, v = v, _pct = t.pct }
                    grand = grand + v
                end
            end
            table.sort(targets, function(a, b) return a.v > b.v end)
        end
    end
    local tTop = targets[1] and targets[1].v or 1
    if tTop <= 0 then tTop = 1 end
    ip.tEmpty:SetShown(#targets == 0)
    for i = 1, TARGET_ROWS do
        local t = ip.targets[i]
        local d = targets[i]
        if d then
            t.name:SetText(d.name or "?")
            t.val:SetText(Utils.FormatNumber(d.v))
            t.pct:SetText(d._pct and string.format("%.0f%%", d._pct)
                or (grand > 0 and string.format("%.0f%%", d.v / grand * 100) or ""))
            t.fill:SetWidth(math.max(1, (t:GetWidth() > 1 and t:GetWidth() or RIGHT_W - 16) * (d.v / tTop)))
            t:Show()
        else
            t:Hide()
        end
    end

    -- schools
    do
        local SCHOOL = { [1] = "school_physical", [2] = "school_holy", [4] = "school_fire", [8] = "school_nature",
                         [16] = "school_frost", [32] = "school_shadow", [64] = "school_arcane" }
        local byGlyph, sum = {}, 0
        if actor and actor.schools and info.key == "damage" then
            for mask, v in pairs(actor.schools) do
                if type(mask) == "number" and type(v) == "number" and v > 0 then
                    local g = SCHOOL[mask] or "school_multi"
                    local e = byGlyph[g]
                    if not e then e = { glyph = g, v = 0, mask = mask }; byGlyph[g] = e end
                    e.v = e.v + v
                    sum = sum + v
                end
            end
        end
        local list = {}
        for _, e in pairs(byGlyph) do list[#list + 1] = e end
        table.sort(list, function(a, b) return a.v > b.v end)
        for i = 1, 4 do
            local s, e = ip.schools[i], list[i]
            if e and sum > 0 then
                s._mask = e.mask
                s.tex:SetTexture("Interface\\AddOns\\EpicDamageMeter\\Textures\\" .. e.glyph)
                s.text:SetText(string.format("%.0f%%", e.v / sum * 100))
                s:Show()
            else
                s._mask = nil
                s:Hide()
            end
        end
    end

    -- utility counters
    if actor then
        ip.utility:SetText(string.format("%s %d   %s %d   %s %d",
            L("Deaths") or "Deaths", actor.deaths or 0,
            L("Interrupts") or "Interrupts", actor.interrupts or 0,
            L("Dispels") or "Dispels", actor.dispels or 0))
    else
        ip.utility:SetText("")
    end
end

-- ────────────────────────────────────────────────────────────────────
function BB:Open(actor, instance)
    self:Create()
    self.instance = instance

    -- Honor the window's display mode. Every mode with per-actor breakdown
    -- data gets its own view; the rest (deaths, threat, activity …) falls
    -- back to the damage view.
    local DM = C.DISPLAY_MODE
    local supported = {
        [DM.DAMAGE_DONE] = DM.DAMAGE_DONE,
        [DM.DPS] = DM.DAMAGE_DONE,
        [DM.HEALING_DONE] = DM.HEALING_DONE,
        [DM.HPS] = DM.HEALING_DONE,
        [DM.OVERHEALING] = DM.OVERHEALING,
        [DM.ABSORBS] = DM.ABSORBS,
        [DM.DAMAGE_TAKEN] = DM.DAMAGE_TAKEN,
        [DM.AVOIDABLE_DAMAGE_TAKEN] = DM.AVOIDABLE_DAMAGE_TAKEN,
        [DM.CASTS] = DM.CASTS,
        [DM.INTERRUPTS] = DM.INTERRUPTS,
        [DM.DISPELS] = DM.DISPELS,
        [DM.MANA_GAINED] = DM.MANA_GAINED,
        [DM.RAGE_GAINED] = DM.RAGE_GAINED,
        [DM.ENERGY_GAINED] = DM.ENERGY_GAINED,
        [DM.RUNIC_POWER_GAINED] = DM.RUNIC_POWER_GAINED,
        [DM.KILLING_BLOWS] = DM.KILLING_BLOWS,
        [DM.ABSORBED_HEALING] = DM.ABSORBED_HEALING,
        [DM.BUFF_UPTIME] = DM.BUFF_UPTIME,
        [DM.DEBUFF_UPTIME] = DM.DEBUFF_UPTIME,
        [DM.VOIDZONE_DAMAGE] = DM.VOIDZONE_DAMAGE,
        [DM.DAMAGE_TAKEN_BY_SPELL] = DM.DAMAGE_TAKEN_BY_SPELL,
        [DM.ENEMY_HEALING] = DM.ENEMY_HEALING,
        [DM.OTHER_RESOURCES] = DM.OTHER_RESOURCES,
        [DM.ALTERNATE_POWER] = DM.ALTERNATE_POWER,
        [DM.DEFENSIVE_COOLDOWNS] = DM.DEFENSIVE_COOLDOWNS,
    }
    local m = instance and instance.mode
    self.mode = (m and supported[m]) or DM.DAMAGE_DONE

    self.segmentIndex = instance and instance.segmentIndex or 0
    self.spellOffset = 0
    self.playerPage = 0
    self.segPage = 0

    local guid = actor and actor.guid
    self._wantLocal, self._wantName = nil, nil
    if guid and not (issecretvalue and issecretvalue(guid)) then
        self.selectedGUID = guid
    else
        self.selectedGUID = nil
        if actor then
            self._wantLocal = actor.isLocalPlayer == true or nil
            if type(actor.name) == "string" and not (issecretvalue and issecretvalue(actor.name)) then
                self._wantName = actor.name
            end
        end
    end

    self.frame:Show()
    self:Refresh()
end

function BB:Toggle()
    if self.frame and self.frame:IsShown() then
        self.frame:Hide()
    else
        self:Open(nil, nil)
    end
end
