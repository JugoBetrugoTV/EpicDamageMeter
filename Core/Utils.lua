--[[
    EpicDamageMeter – Utils
    Number formatting, class colors, C_Timer polyfill, Secret Value handling.
]]

local ADDON_NAME, EDM = ...

-- C_Timer polyfill for older WoW versions (MoP, etc.) that don't have C_Timer
if not C_Timer then
    C_Timer = {}

    local timerFrame = CreateFrame("Frame")
    local timers = {}
    local timerID = 0

    timerFrame:SetScript("OnUpdate", function(self, elapsed)
        local now = GetTime()
        for id, timer in pairs(timers) do
            if now >= timer.endTime then
                timers[id] = nil
                local success, err = pcall(timer.callback)
                if not success then
                    print("|cffff0000Timer Error:|r " .. tostring(err))
                end
            end
        end
    end)

    function C_Timer.After(delay, callback)
        timerID = timerID + 1
        timers[timerID] = {
            endTime = GetTime() + delay,
            callback = callback
        }
    end

    function C_Timer.NewTimer(delay, callback)
        local timer = { cancelled = false }
        timerID = timerID + 1
        local id = timerID
        timers[id] = {
            endTime = GetTime() + delay,
            callback = function()
                if not timer.cancelled then
                    callback()
                end
            end
        }
        function timer:Cancel()
            self.cancelled = true
            timers[id] = nil
        end
        return timer
    end

    function C_Timer.NewTicker(interval, callback, iterations)
        local ticker = { cancelled = false, count = 0 }
        local function tick()
            if ticker.cancelled then return end
            ticker.count = ticker.count + 1
            callback(ticker)
            if not iterations or ticker.count < iterations then
                C_Timer.After(interval, tick)
            end
        end
        C_Timer.After(interval, tick)
        function ticker:Cancel()
            self.cancelled = true
        end
        return ticker
    end
end

EDM.Utils = {}
local Utils = EDM.Utils
local C = EDM.Constants

-- WoW 12.0 Secret Values: Convert a potentially tainted number into a plain number.
-- Secret Values can't be compared/formatted directly. We try multiple approaches:
-- 1. Direct tonumber + comparison test
-- 2. string.format → string.byte extraction → reconstruct plain string → tonumber
-- 3. Fall back to 0
function Utils.ResolveNumber(val)
    if val == nil then return 0 end

    -- IMPORTANT: SecretValues can be compared (`n > 0` doesn't throw) and
    -- can be passed to tonumber (which returns the still-secret value), so
    -- the previous fast-path returned them unchanged. The caller then did
    -- arithmetic or string.format on a SecretValue and got either a taint
    -- error or a tainted raw-float string ("687.46350097656 DPS"). Catch
    -- SecretValues here and force the slow-path byte-rebuild.
    local isSecret = issecretvalue and issecretvalue(val)

    -- Fast path: only for plain (non-secret) numbers
    if not isSecret then
        local n = tonumber(val)
        if n then
            local ok = pcall(function() return n > 0 end)
            if ok then return n end -- clean number
        end
    end

    -- Slow path: extract via string.format → string.byte → reconstruct
    -- string.format produces a tainted string, but string.byte returns plain byte values
    local fmtOk, formatted = pcall(string.format, "%.0f", val)
    if fmtOk and formatted then
        local lenOk, len = pcall(function() return #formatted end)
        if lenOk and len and len > 0 and len < 30 then
            local chars = {}
            local allGood = true
            for i = 1, len do
                local bOk, byte = pcall(string.byte, formatted, i)
                if bOk and byte then
                    chars[i] = string.char(byte)
                else
                    allGood = false
                    break
                end
            end
            if allGood and #chars > 0 then
                local plainStr = table.concat(chars)
                local plainNum = tonumber(plainStr)
                if plainNum then return plainNum end
            end
        end
    end

    return 0
end

-- How many decimals abbreviated numbers carry (Settings > Appearance > Bar
-- Content > Decimal Places). 0, 1 or 2; 1 is the long-standing look.
function Utils.GetDecimals()
    local d = EDM.db and EDM.db.profile and EDM.db.profile.display
              and EDM.db.profile.display.numberDecimals
    if d == 0 or d == 2 then return d end
    return 1
end

-- Abbreviate a number that cannot be read (a SecretValue in combat) with the
-- same breakpoints and decimals FormatNumber uses on readable ones. A bare
-- AbbreviateNumbers(v) falls back to the client's own default and prints a
-- long fraction; the client takes a config instead, built the way the
-- reference meter builds its own: each tier names the divisor that leaves
-- the significant digits (significandDivisor) and the one that turns them
-- back into a fraction (fractionDivisor), so floor(v / sig) / frac is the
-- shown figure. Below 1000 the reference shows whole numbers; so do we.
local abbreviateConfigs = {}

local function getAbbreviateConfig(decimals)
    local cached = abbreviateConfigs[decimals]
    if cached ~= nil then return cached or nil end
    local built = false
    if CreateAbbreviateConfig then
        local frac = 10 ^ decimals
        local ok, cfg = pcall(CreateAbbreviateConfig, {
            { breakpoint = 1000000000, abbreviation = "B", significandDivisor = 1000000000 / frac, fractionDivisor = frac, abbreviationIsGlobal = false },
            { breakpoint = 1000000,    abbreviation = "M", significandDivisor = 1000000 / frac,    fractionDivisor = frac, abbreviationIsGlobal = false },
            { breakpoint = 1000,       abbreviation = "K", significandDivisor = 1000 / frac,       fractionDivisor = frac, abbreviationIsGlobal = false },
            { breakpoint = 0.000001,   abbreviation = "",  significandDivisor = 1,                 fractionDivisor = 1,    abbreviationIsGlobal = false },
        })
        if ok and cfg then built = { config = cfg } end
    end
    abbreviateConfigs[decimals] = built
    return built or nil
end

function Utils.AbbreviateSecret(v)
    if not AbbreviateNumbers then return "?" end
    local opts = getAbbreviateConfig(Utils.GetDecimals())
    if opts then
        local ok, out = pcall(AbbreviateNumbers, v, opts)
        if ok and out ~= nil then return out end
    end
    return AbbreviateNumbers(v)
end

-- The minimap button wears the addon's own ring (Textures/minimap_ring,
-- gold-edged graphite, orange on hover) around the logo instead of the
-- game's round tracking border. LibDBIcon builds the button; it keeps its
-- border and background textures local, so they are found by the file ids it
-- gave them, and re-laid around the button's centre. The library itself is
-- untouched (it must stay the genuine upstream file).
function Utils.StyleMinimapButton(name)
    local LDBI = LibStub and LibStub("LibDBIcon-1.0", true)
    local btn = LDBI and LDBI.GetMinimapButton and LDBI:GetMinimapButton(name)
    if not btn or btn._edmRing then return end
    local TEXP = "Interface\\AddOns\\EpicDamageMeter\\Textures\\"
    local border, background
    for _, region in ipairs({ btn:GetRegions() }) do
        if region.GetObjectType and region:GetObjectType() == "Texture" then
            local tex = region:GetTexture()
            if tex == 136430 then border = region
            elseif tex == 136467 then background = region end
        end
    end
    if not border then return end
    btn._edmRing = true

    if background then background:Hide() end
    border:ClearAllPoints()
    border:SetPoint("CENTER", btn, "CENTER", 0, 0)
    border:SetSize(35, 35)
    border:SetTexture(TEXP .. "minimap_ring")
    border:SetTexCoord(0, 1, 0, 1)

    if btn.icon then
        btn.icon:ClearAllPoints()
        btn.icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
        btn.icon:SetSize(24, 24)
    end

    -- Hover: the orange ring. The library's own handlers run first.
    btn:HookScript("OnEnter", function() border:SetTexture(TEXP .. "minimap_ring_hover") end)
    btn:HookScript("OnLeave", function() border:SetTexture(TEXP .. "minimap_ring") end)
end

-- Number formatting (resolves Secret Values first)
function Utils.FormatNumber(number, format)
    if not number then return "0" end
    -- Resolve secret values before any comparison/formatting
    number = Utils.ResolveNumber(number)
    if number == 0 then return "0" end

    format = format or "SHORT"

    if format == "FULL" then
        return string.format("%.0f", number)
    elseif format == "COMMA" then
        local formatted = string.format("%.0f", number)
        local k
        while true do
            formatted, k = string.gsub(formatted, "^(-?%d+)(%d%d%d)", '%1,%2')
            if k == 0 then break end
        end
        return formatted
    else -- SHORT
        local decimals = Utils.GetDecimals()
        for _, abbr in ipairs(C.NUMBER_ABBREVIATIONS) do
            if math.abs(number) >= abbr.threshold then
                return string.format("%." .. decimals .. "f%s", number / abbr.threshold, abbr.suffix)
            end
        end
        -- Below the smallest abbreviation (1000) this used %.0f, which threw
        -- the fraction away: a 4.52 DPS reading showed as "5". The configured
        -- decimals are useful and still narrow enough for the column. Whole
        -- numbers keep no decimal at all, so "12" does not become "12.0".
        if decimals == 0 or number == math.floor(number) then
            return string.format("%.0f", number)
        end
        return string.format("%." .. decimals .. "f", number)
    end
end

-- Parse abbreviated number string back to number ("32.5K" → 32500, "1.2M" → 1200000)
function Utils.ParseAbbrev(text)
    if not text or text == "" then return 0 end
    local num, suffix = tostring(text):match("([%d%.%,]+)%s*([KkMmBb]?)")
    if not num then return 0 end
    num = num:gsub(",", ".")  -- handle locale comma as decimal
    local n = tonumber(num) or 0
    if suffix == "K" or suffix == "k" then n = n * 1000
    elseif suffix == "M" or suffix == "m" then n = n * 1000000
    elseif suffix == "B" or suffix == "b" then n = n * 1000000000 end
    return n
end

-- Time formatting
function Utils.FormatTime(seconds)
    -- Wash through tonumber to strip SecretValue taint (PvP arenas)
    seconds = tonumber(tostring(seconds or 0)) or 0
    if seconds <= 0 then return "0:00" end

    local hours = math.floor(seconds / 3600)
    local mins = math.floor((seconds % 3600) / 60)
    local secs = math.floor(seconds % 60)

    if hours > 0 then
        return string.format("%d:%02d:%02d", hours, mins, secs)
    else
        return string.format("%d:%02d", mins, secs)
    end
end

-- Percentage formatting
function Utils.FormatPercent(value, total)
    -- Wash through tonumber to strip SecretValue taint (PvP arenas)
    value = tonumber(tostring(value or 0)) or 0
    total = tonumber(tostring(total or 0)) or 0
    if total == 0 then return "0%" end
    local percent = (value / total) * 100
    if percent < 1 then
        return string.format("%.1f%%", percent)
    else
        return string.format("%.0f%%", percent)
    end
end

-- Get class icon (fileDataID) — works on all WoW clients
function Utils.GetClassIcon(class)
    -- A secret cannot be a table key; a flagged meter table can hand one out.
    if issecretvalue and issecretvalue(class) then return C.CLASS_ICONS.UNKNOWN end
    return C.CLASS_ICONS[class] or C.CLASS_ICONS.UNKNOWN
end

-- Get class color
function Utils.GetClassColor(class)
    if issecretvalue and issecretvalue(class) then class = nil end
    local color = (class and C.CLASS_COLORS[class]) or C.CLASS_COLORS.UNKNOWN
    return color.r, color.g, color.b
end

-- Get class color as hex
function Utils.GetClassColorHex(class)
    local r, g, b = Utils.GetClassColor(class)
    return string.format("%02x%02x%02x", r * 255, g * 255, b * 255)
end

-- Color text with class color
function Utils.ClassColorText(text, class)
    local hex = Utils.GetClassColorHex(class)
    return "|cff" .. hex .. text .. "|r"
end

-- Get school color
function Utils.GetSchoolColor(school)
    school = school or 1
    local color = C.SCHOOL_COLORS[school]
    if not color then
        -- Handle combined schools by finding the primary
        for _, schoolId in ipairs({64, 32, 16, 8, 4, 2, 1}) do
            if bit.band(school, schoolId) > 0 then
                color = C.SCHOOL_COLORS[schoolId]
                break
            end
        end
    end
    return color or C.SCHOOL_COLORS[1]
end

-- Flag-based utility functions (flags come from CLEU)
-- Guarded for Retail compatibility: C.UNIT_FLAGS only exists in Classic/TBC

-- Check if unit is player controlled
function Utils.IsPlayerControlled(flags)
    if not flags then return false end
    if not C.UNIT_FLAGS then return false end
    return bit.band(flags, C.UNIT_FLAGS.CONTROL_PLAYER) > 0
end

-- Check if unit is friendly
function Utils.IsFriendly(flags)
    if not flags then return false end
    if not C.UNIT_FLAGS then return false end
    return bit.band(flags, C.UNIT_FLAGS.REACTION_FRIENDLY) > 0
end

-- Check if unit is in our group (party/raid)
function Utils.IsInGroup(flags)
    if not flags then return false end
    if not C.UNIT_FLAGS then return false end
    local mask = bit.bor(
        C.UNIT_FLAGS.AFFILIATION_MINE,
        C.UNIT_FLAGS.AFFILIATION_PARTY,
        C.UNIT_FLAGS.AFFILIATION_RAID
    )
    return bit.band(flags, mask) > 0
end

-- Check if unit is a pet/guardian
function Utils.IsPet(flags)
    if not flags then return false end
    if not C.UNIT_FLAGS then return false end
    local mask = bit.bor(C.UNIT_FLAGS.TYPE_PET, C.UNIT_FLAGS.TYPE_GUARDIAN)
    return bit.band(flags, mask) > 0
end

-- Check if unit is an NPC
function Utils.IsNPC(flags)
    if not flags then return false end
    if not C.UNIT_FLAGS then return false end
    return bit.band(flags, C.UNIT_FLAGS.TYPE_NPC) > 0
end

-- Get unit type string
function Utils.GetUnitType(flags)
    if not flags then return "UNKNOWN" end
    if not C.UNIT_FLAGS then return "UNKNOWN" end
    if Utils.IsPet(flags) then
        return "PET"
    elseif bit.band(flags, C.UNIT_FLAGS.TYPE_PLAYER) > 0 then
        return "PLAYER"
    elseif Utils.IsNPC(flags) then
        return "NPC"
    else
        return "UNKNOWN"
    end
end

-- GUID parsing
function Utils.ParseGUID(guid)
    if not guid then return nil end

    local unitType, _, serverID, instanceID, zoneUID, npcID, spawnUID = strsplit("-", guid)

    return {
        type = unitType,
        serverID = serverID,
        instanceID = instanceID,
        zoneUID = zoneUID,
        npcID = npcID and tonumber(npcID),
        spawnUID = spawnUID,
    }
end

-- Get player info from GUID
function Utils.GetPlayerInfo(guid)
    if not guid then return nil end

    local _, class, _, race, sex, name, realm = GetPlayerInfoByGUID(guid)

    return {
        class = class,
        race = race,
        sex = sex,
        name = name,
        realm = realm,
    }
end

-- Table utilities
function Utils.DeepCopy(orig)
    local orig_type = type(orig)
    local copy
    if orig_type == 'table' then
        copy = {}
        for orig_key, orig_value in next, orig, nil do
            copy[Utils.DeepCopy(orig_key)] = Utils.DeepCopy(orig_value)
        end
        setmetatable(copy, Utils.DeepCopy(getmetatable(orig)))
    else
        copy = orig
    end
    return copy
end

function Utils.TableMerge(t1, t2)
    for k, v in pairs(t2) do
        if type(v) == "table" and type(t1[k]) == "table" then
            Utils.TableMerge(t1[k], v)
        else
            t1[k] = v
        end
    end
    return t1
end

function Utils.TableCount(tbl)
    local count = 0
    for _ in pairs(tbl) do
        count = count + 1
    end
    return count
end

function Utils.TableKeys(tbl)
    local keys = {}
    for k in pairs(tbl) do
        table.insert(keys, k)
    end
    return keys
end

-- Sort table by value
function Utils.SortByValue(tbl, key, descending)
    local sorted = {}
    for k, v in pairs(tbl) do
        table.insert(sorted, { key = k, value = v })
    end

    table.sort(sorted, function(a, b)
        local aVal = key and a.value[key] or a.value
        local bVal = key and b.value[key] or b.value
        if descending then
            return aVal > bVal
        else
            return aVal < bVal
        end
    end)

    return sorted
end

-- Color utilities
function Utils.HexToRGB(hex)
    hex = hex:gsub("#", "")
    return tonumber("0x" .. hex:sub(1, 2)) / 255,
           tonumber("0x" .. hex:sub(3, 4)) / 255,
           tonumber("0x" .. hex:sub(5, 6)) / 255
end

function Utils.RGBToHex(r, g, b)
    return string.format("%02x%02x%02x", r * 255, g * 255, b * 255)
end

function Utils.ColorGradient(perc, ...)
    if perc >= 1 then
        local r, g, b = select(select('#', ...) - 2, ...)
        return r, g, b
    elseif perc <= 0 then
        local r, g, b = ...
        return r, g, b
    end

    local num = select('#', ...) / 3
    local segment, relperc = math.modf(perc * (num - 1))
    local r1, g1, b1, r2, g2, b2 = select((segment * 3) + 1, ...)

    return r1 + (r2 - r1) * relperc,
           g1 + (g2 - g1) * relperc,
           b1 + (b2 - b1) * relperc
end

-- Create color from percent (green -> yellow -> red)
function Utils.GetPercentColor(percent)
    return Utils.ColorGradient(percent,
        0, 1, 0,      -- Green
        1, 1, 0,      -- Yellow
        1, 0, 0       -- Red
    )
end

-- String utilities
function Utils.Trim(str)
    return str:match("^%s*(.-)%s*$")
end

function Utils.Split(str, sep)
    local parts = {}
    for part in str:gmatch("[^" .. sep .. "]+") do
        table.insert(parts, part)
    end
    return parts
end

-- Animation easing functions
function Utils.EaseOutQuad(t)
    return t * (2 - t)
end

function Utils.EaseInOutQuad(t)
    return t < 0.5 and 2 * t * t or 1 - (-2 * t + 2)^2 / 2
end

function Utils.EaseOutElastic(t)
    local c4 = (2 * math.pi) / 3
    if t == 0 then return 0 end
    if t == 1 then return 1 end
    return 2^(-10 * t) * math.sin((t * 10 - 0.75) * c4) + 1
end

-- ══════════════════════════════════════════════════════════════════════════
-- SAFE FONT — Shared helper for Classic/TBC font resilience
-- SetFont can silently fail on Classic clients: pcall returns true but the
-- font is internally nil.  SafeSetFont verifies via GetFont() and falls
-- back to Fonts\FRIZQT__.TTF.
-- ══════════════════════════════════════════════════════════════════════════

local DEFAULT_FONT = "Fonts\\FRIZQT__.TTF"

-- Register events without letting a blocked call take the addon down.
--
-- On 12.0 RegisterEvent is protected while an addon restriction is active —
-- a PvP match being the common case. Calling it then raises
-- ADDON_ACTION_FORBIDDEN, and since our own UI toggles can fire mid-match
-- that produced a wall of errors.
--
-- A blocked registration is not simply dropped: it goes on a queue and is
-- retried when the restriction lifts. The client announces that through
-- ADDON_RESTRICTION_STATE_CHANGED, which is the same signal the reference
-- meter watches to track which restrictions are currently active. Without
-- the retry, a Broadcaster option switched on inside an arena would stay
-- dead until /reload.

local pendingRegistrations = {}
local retryFrame

local function flushPendingRegistrations()
    if #pendingRegistrations == 0 then return end
    local stillBlocked = {}
    for _, entry in ipairs(pendingRegistrations) do
        local ok = pcall(entry.frame.RegisterEvent, entry.frame, entry.event)
        if ok then
            Utils.Debug("Re-registered " .. tostring(entry.event) .. " after restriction lifted")
        else
            stillBlocked[#stillBlocked + 1] = entry
        end
    end
    pendingRegistrations = stillBlocked
end

local function ensureRetryFrame()
    if retryFrame then return end
    retryFrame = CreateFrame("Frame")
    retryFrame:SetScript("OnEvent", function() flushPendingRegistrations() end)
    -- ADDON_RESTRICTION_STATE_CHANGED exists only on 12.0+. Registering an
    -- unknown event raises, so this is guarded; the older clients that lack
    -- it also never restrict, so they never need the retry. Leaving combat
    -- and zoning are cheap extra chances to drain the queue.
    pcall(retryFrame.RegisterEvent, retryFrame, "ADDON_RESTRICTION_STATE_CHANGED")
    pcall(retryFrame.RegisterEvent, retryFrame, "PLAYER_REGEN_ENABLED")
    pcall(retryFrame.RegisterEvent, retryFrame, "PLAYER_ENTERING_WORLD")
end

local function queueRegistration(frame, event)
    for _, entry in ipairs(pendingRegistrations) do
        if entry.frame == frame and entry.event == event then return end
    end
    pendingRegistrations[#pendingRegistrations + 1] = { frame = frame, event = event }
    ensureRetryFrame()
end

-- True while the client has ANY addon restriction active.
--
-- Asking first is the only thing that works: the block happens below Lua, so
-- wrapping the call in pcall catches nothing and the client raises
-- ADDON_ACTION_FORBIDDEN anyway. The restriction types are the same set the
-- reference meter tracks.
local RESTRICTION_TYPES
function Utils.IsAddOnRestricted()
    if not C_RestrictedActions or not C_RestrictedActions.GetAddOnRestrictionState then
        return false   -- pre-12.0 clients have no restrictions at all
    end
    if not RESTRICTION_TYPES then
        RESTRICTION_TYPES = {}
        local E = Enum and Enum.AddOnRestrictionType
        if E then
            for _, key in ipairs({ "Combat", "Encounter", "ChallengeMode", "PvPMatch", "Map" }) do
                if E[key] then RESTRICTION_TYPES[#RESTRICTION_TYPES + 1] = E[key] end
            end
        end
    end
    for _, restrictionType in ipairs(RESTRICTION_TYPES) do
        local ok, state = pcall(C_RestrictedActions.GetAddOnRestrictionState, restrictionType)
        if ok and state and state > 0 then return true end
    end
    return false
end

-- Returns true when every event was registered right away.
function Utils.SafeRegisterEvents(frame, ...)
    if not frame or not frame.RegisterEvent then return false end

    -- Check before touching RegisterEvent at all. Calling it while restricted
    -- is what produced the ADDON_ACTION_FORBIDDEN reports.
    if Utils.IsAddOnRestricted() then
        for i = 1, select("#", ...) do
            local event = select(i, ...)
            if event then queueRegistration(frame, event) end
        end
        Utils.Debug("Registration deferred: addon actions are currently restricted")
        return false
    end

    local allOk = true
    for i = 1, select("#", ...) do
        local event = select(i, ...)
        if event then
            local ok, err = pcall(frame.RegisterEvent, frame, event)
            if not ok then
                allOk = false
                queueRegistration(frame, event)
                Utils.Debug("RegisterEvent failed for " .. tostring(event)
                    .. " (queued for retry): " .. tostring(err))
            end
        end
    end
    return allOk
end

function Utils.SafeSetFont(fs, path, size, flags)
    if not fs then return end
    pcall(fs.SetFont, fs, path, size, flags)
    -- Verify the font applied at the REQUESTED size. On Classic/SoD, SetFont
    -- with a custom (LSM) font can silently fail at login: no error is raised
    -- and GetFont() still returns the PREVIOUS font at the old (small) size.
    -- A plain "did GetFont return something?" check passes in that case, so the
    -- user-set size (e.g. 16pt) wouldn't take until they nudged a slider. Compare
    -- the actual size and fall back to the always-available default font — which
    -- applies reliably even early in login — so the size is correct on first paint.
    local curPath, curSize = fs:GetFont()
    local sizeOk = curPath and curSize and math.abs((curSize or 0) - (size or 0)) < 0.5
    if not sizeOk then
        pcall(fs.SetFont, fs, DEFAULT_FONT, size, flags or "")
    end
    -- Last resort: bare minimum
    if not fs:GetFont() then
        pcall(fs.SetFont, fs, DEFAULT_FONT, size, "")
    end
end

-- ══════════════════════════════════════════════════════════════════════════
-- EXPANDED DEBUG SYSTEM — Categorised logging, error capture, diagnostics
-- ══════════════════════════════════════════════════════════════════════════

-- Debug categories with colour codes
Utils.DebugCategories = {
    CORE    = {color = "|cff00ff00",   label = "CORE"},     -- green
    COMBAT  = {color = "|cffff8800",   label = "COMBAT"},   -- orange
    DATA    = {color = "|cff00ccff",   label = "DATA"},     -- cyan
    PVP     = {color = "|cffff00ff",   label = "PVP"},      -- magenta
    UI      = {color = "|cff88ff88",   label = "UI"},       -- light green
    GRAPH   = {color = "|cffffff00",   label = "GRAPH"},    -- yellow
    PARSER  = {color = "|cffcc88ff",   label = "PARSER"},   -- purple
    ERROR   = {color = "|cffff0000",   label = "ERROR"},    -- red
}

-- Ring buffer for debug log (last 500 entries)
Utils._debugLog  = {}
Utils._errorLog  = {}
local DEBUG_LOG_MAX = 500
local ERROR_LOG_MAX = 200

local function isDebugOn()
    return EDM.db and EDM.db.profile and EDM.db.profile.advanced
           and EDM.db.profile.advanced.debugMode
end

-- Legacy Utils.Debug — still works, now routes through the category system
function Utils.Debug(...)
    if isDebugOn() then
        print("|cff00ff00[EDM Debug]|r", ...)
    end
end

-- Categorised debug: Utils.DebugCat("COMBAT", "started segment", name)
function Utils.DebugCat(category, ...)
    if not isDebugOn() then return end
    local cat = Utils.DebugCategories[category] or Utils.DebugCategories.CORE
    local ts = date("%H:%M:%S")
    print(cat.color .. "[EDM " .. cat.label .. " " .. ts .. "]|r", ...)
    -- Store in ring buffer
    local msg = table.concat({tostringall(...)}, " ")
    local log = Utils._debugLog
    log[#log + 1] = {time = ts, cat = category, msg = msg}
    if #log > DEBUG_LOG_MAX then table.remove(log, 1) end
end

-- Silent error capture — always stored, printed only when debug mode is on
-- Four valid colour numbers (0..1) from a { r, g, b, a } table, whatever it holds:
-- a missing or odd component takes the fallback. The texture and backdrop colour
-- calls refuse a nil or non-number outright (and raise), and a colour table that
-- came out of saved settings or a colour picker is not guaranteed to be whole.
function Utils.RGBA(c, dr, dg, db, da)
    local function num(v, d)
        if type(v) == "number" and v == v and not (issecretvalue and issecretvalue(v)) then
            if v < 0 then return 0 elseif v > 1 then return 1 end
            return v
        end
        return d
    end
    if type(c) ~= "table" then return dr, dg, db, da end
    local r, g, b, a = c.r or c[1], c.g or c[2], c.b or c[3], c.a or c[4]
    -- A colour that needed the fallback is recorded (the first few times), with
    -- what it actually held, so the source of a broken colour can be found.
    if (type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number")
       and (Utils._badColors or 0) < 5 and Utils.LogError then
        Utils._badColors = (Utils._badColors or 0) + 1
        local okS, s = pcall(function()
            return string.format("r=%s g=%s b=%s a=%s", type(r), type(g), type(b), type(a))
        end)
        Utils.LogError("COLOR", "colour table with a non-number component: " .. (okS and s or "?"))
    end
    return num(r, dr), num(g, dg), num(b, db), num(a, da)
end

function Utils.LogError(system, ...)
    local ts = date("%H:%M:%S")
    local msg = table.concat({tostringall(...)}, " ")
    local log = Utils._errorLog
    -- The same failure on every tick must not push everything else out of the log.
    local last = log[#log]
    if last and last.system == system and last.msg == msg then
        last.time = ts
        last.count = (last.count or 1) + 1
        return
    end
    log[#log + 1] = {time = ts, system = system, msg = msg}
    if #log > ERROR_LOG_MAX then table.remove(log, 1) end
    if isDebugOn() then
        print("|cffff0000[EDM ERROR " .. system .. " " .. ts .. "]|r", msg)
    end
end

-- Error handling wrapper (enhanced — now logs to error buffer)
function Utils.SafeCall(func, ...)
    local success, result = pcall(func, ...)
    if not success then
        Utils.LogError("SafeCall", result)
    end
    return success, result
end

-- Data validation — checks nil, NaN, SecretValue; returns washed number
-- Usage: local val, ok = Utils.ValidateNum(ctx, label, raw)
function Utils.ValidateNum(context, label, value)
    if value == nil then
        Utils.LogError(context, label, "is nil")
        return 0, false
    end
    if issecretvalue and issecretvalue(value) then
        Utils.DebugCat("PVP", context .. ": " .. label .. " is SecretValue")
        local washed = tonumber(tostring(value)) or 0
        return washed, true
    end
    local n = tonumber(value)
    if n == nil then
        Utils.LogError(context, label, "not a number:", tostring(value))
        return 0, false
    end
    if n ~= n then -- NaN
        Utils.LogError(context, label, "is NaN")
        return 0, false
    end
    return n, true
end

-- Helper: count entries in a hash table
function Utils.TableCount(t)
    if not t then return 0 end
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

-- ── System diagnostic scan ──────────────────────────────────────────────
function Utils.RunDiagnostic()
    local results = {}
    local function chk(name, condition, detail)
        results[#results + 1] = {
            name = name,
            ok = not not condition,
            detail = detail or (condition and "OK" or "FAIL"),
        }
    end

    -- Core
    chk("Addon loaded",         EDM ~= nil)
    chk("Database (AceDB)",     EDM.db ~= nil)
    chk("Profile",              EDM.db and EDM.db.profile ~= nil)
    chk("Constants",            EDM.Constants ~= nil)
    chk("Utils",                EDM.Utils ~= nil)

    -- Modules
    chk("Database module",      EDM.Database ~= nil)
    chk("Parser",               EDM.Parser ~= nil)
    chk("Combat module",        EDM.Combat ~= nil)

    -- UI
    chk("UI table",             EDM.UI ~= nil)
    chk("MainFrame",            EDM.UI ~= nil)
    chk("Config UI",            EDM.Config ~= nil)
    chk("Graph",                EDM.Graph ~= nil)
    chk("DetailWindow",         EDM.DetailWindow ~= nil)
    chk("ArenaSummary",         EDM.UI and EDM.UI.ArenaSummary ~= nil)
    chk("DeathRecap",           EDM.UI and EDM.UI.DeathRecap ~= nil)

    -- WoW APIs
    chk("C_DamageMeter",        C_DamageMeter ~= nil,
        C_DamageMeter and "Available" or "Not available (Classic?)")
    chk("issecretvalue",        issecretvalue ~= nil,
        issecretvalue and "Available (PvP taint guard)" or "Not available")
    chk("AbbreviateNumbers",    AbbreviateNumbers ~= nil)

    -- Data state
    local DB = EDM.Database
    if DB and DB.Data then
        local seg = DB.Data.currentSegment
        chk("Current segment",  seg ~= nil,
            seg and ("dur=" .. string.format("%.1f", tonumber(tostring(seg.duration or 0)) or 0)
                  .. "  dmg=" .. (tonumber(tostring(seg.totalDamage or 0)) or 0)
                  .. "  heal=" .. (tonumber(tostring(seg.totalHealing or 0)) or 0))
                or "No active segment")
        -- The field is called actors. And on the meter path it only fills when the
        -- fight ends, so an empty one during a fight is no failure.
        local nPlayers = seg and seg.actors and Utils.TableCount(seg.actors) or 0
        chk("Segment players",  nPlayers > 0 or EDM.useMeterAPI or not InCombatLockdown(),
            nPlayers .. " players tracked" .. (nPlayers == 0 and " (filled when a fight ends)" or ""))
        local nSegs = DB.Data.segments and #DB.Data.segments or 0
        chk("Total segments",   true, nSegs .. " stored")
    elseif DB then
        chk("DB.Data",          false, "Database not initialized")
    end

    -- SecretValue live test
    if C_DamageMeter and C_DamageMeter.GetDamageDone then
        local ok, data = pcall(C_DamageMeter.GetDamageDone)
        if ok and data and data[1] then
            local val = data[1].totalDamage
            local isSV = issecretvalue and issecretvalue(val)
            chk("SecretValue active", true,
                isSV and "|cffff00ffYES|r — arena/BG tainted mode" or "No — normal mode")
        else
            chk("C_DamageMeter data", true, "No data yet (out of combat?)")
        end
    end

    -- Did anything this addon wrote last session actually come back? If not,
    -- every "it forgot my settings" report is the client discarding saved
    -- variables, not the addon failing to write them.
    do
        local stamp = (EDM.db and EDM.db.sv and EDM.db.sv._savedAt)
            or (EDM.db and EDM.db.global and EDM.db.global._savedAt)
        local nWin = 0
        local cw = EDM.db and EDM.db.char and EDM.db.char.windows
        if cw then for _ in pairs(cw) do nWin = nWin + 1 end end
        local pw = EDM.db and EDM.db.profile and EDM.db.profile._windows
        local nProf = 0
        if pw then for _ in pairs(pw) do nProf = nProf + 1 end end
        -- The single most useful fact when settings will not stick: were the
        -- saved variables actually there when the database was built?
        chk("SV present at init", EDM._svWasNil ~= true,
            EDM._svWasNil == true
                and "|cffff5555NO|r - an empty table was installed instead"
                or (EDM._svWasNil == false and "yes" or "unknown"))
        chk("Saved variables", stamp ~= nil,
            stamp and ("restored from last session ("
                .. date("%H:%M:%S", stamp) .. ")")
            or "|cffff5555nothing restored|r - log out once, then rerun")
        chk("Stored window geometry", (nWin + nProf) > 0,
            nWin .. " per character, " .. nProf .. " in profile")
        -- Which windows came back from a save and which fell back to the
        -- default placement. A window reading "default" while geometry is
        -- stored above means the restore is not finding it.
        local restored, defaulted = 0, 0
        if EDM.UI and EDM.UI.instances then
            for _, inst in pairs(EDM.UI.instances) do
                if inst._placedBy == "restore" then restored = restored + 1
                elseif inst._placedBy == "default" then defaulted = defaulted + 1 end
            end
        end
        chk("Windows restored", defaulted == 0 or (nWin + nProf) == 0,
            restored .. " from save, " .. defaulted .. " placed by default")
        -- Per window: what the restore read, against where the frame sits now.
        -- "read BOTTOMRIGHT, now CENTER" means something repositioned it after
        -- the restore; "read none" means the restore still found nothing.
        if EDM.UI and EDM.UI.instances then
            for id, inst in pairs(EDM.UI.instances) do
                local now = "?"
                if inst.frame and inst.frame.GetPoint then
                    local okP, p = pcall(inst.frame.GetPoint, inst.frame)
                    if okP and p then now = tostring(p) end
                end
                chk("Window " .. tostring(id), (inst._geomRead or "none") ~= "none",
                    "read " .. tostring(inst._geomRead or "none") .. ", now " .. now)
            end
        end
    end

    -- Combat log reachability. Everything above can be green while the addon
    -- still records nothing, because a missing
    -- CombatLogGetCurrentEventInfo makes the parser drop every event silently.
    -- On a client fed by the meter API the combat log is not used at all, so
    -- its read function being absent is the expected state, not a failure.
    chk("CombatLogGetCurrentEventInfo", CombatLogGetCurrentEventInfo ~= nil or EDM.useMeterAPI,
        CombatLogGetCurrentEventInfo and "Available"
        or (EDM.useMeterAPI and "not used here (the meter API feeds the windows)" or "|cffff5555MISSING|r"))
    local seen, okc = EDM.cleuSeen or 0, EDM.cleuOk or 0
    chk("Combat log events", seen == 0 or okc > 0,
        seen == 0 and "none received yet (fight something, then rerun)"
        or (okc == 0
            and ("|cffff5555" .. seen .. " fired, 0 readable|r - the event works, "
                 .. "the read function does not")
            or (seen .. " fired, " .. okc .. " readable")))

    -- Which pieces of the meter API this client actually has. The namespace
    -- existing says nothing about the functions in it.
    if C_DamageMeter then
        local want = { "GetCombatSessionFromType", "GetCombatSessionFromID",
                       "GetDamageDone", "GetHealingDone" }
        local have, miss = {}, {}
        for _, fn in ipairs(want) do
            if type(C_DamageMeter[fn]) == "function" then
                have[#have + 1] = fn
            else
                miss[#miss + 1] = fn
            end
        end
        chk("C_DamageMeter API", #have > 0,
            (#have > 0 and ("has " .. table.concat(have, ", ")) or "nothing usable")
            .. (#miss > 0 and ("  |cff888888missing: " .. table.concat(miss, ", ") .. "|r") or ""))
    end

    chk("Combat log path active", true,
        EDM.hasCombatLog and "yes (hasCombatLog = true)" or "no - using the meter API")

    -- Error log
    local nErr = #Utils._errorLog
    chk("Error log", nErr == 0,
        nErr == 0 and "Clean — 0 errors" or ("|cffff0000" .. nErr .. " errors recorded|r"))

    return results
end

-- Print diagnostic to chat
function Utils.PrintDiagnostic()
    print("|cff00ff00[EDM Diagnostic]|r ──────────────────────────────")
    for _, r in ipairs(Utils.RunDiagnostic()) do
        local icon = r.ok and "|cff00ff00OK|r" or "|cffff0000X|r"
        print("  " .. icon .. "  " .. r.name .. "  |cff888888" .. (r.detail or "") .. "|r")
    end
    -- Show recent errors
    local el = Utils._errorLog
    if #el > 0 then
        print("|cffff0000[Recent Errors — last 10]|r")
        local start = math.max(1, #el - 9)
        for i = start, #el do
            local e = el[i]
            print("  |cffff0000[" .. e.time .. " " .. e.system .. "]|r " .. e.msg)
        end
    end
    print("|cff00ff00[EDM]|r ── Scan complete ──────────────────────")
end

-- Print recent errors
function Utils.PrintErrors()
    local el = Utils._errorLog
    if #el == 0 then
        print("|cff00ff00[EDM]|r No errors recorded.")
        return
    end
    print("|cffff0000[EDM Error Log — " .. #el .. " total]|r")
    local start = math.max(1, #el - 24)
    for i = start, #el do
        local e = el[i]
        print("  |cffff0000[" .. e.time .. " " .. e.system .. "]|r " .. e.msg)
    end
end

-- Print debug log (last N messages, optional category filter)
function Utils.PrintDebugLog(count, catFilter)
    local dl = Utils._debugLog
    if #dl == 0 then
        print("|cff00ff00[EDM]|r Debug log is empty.")
        return
    end
    count = count or 30
    catFilter = catFilter and catFilter:upper() or nil
    local filtered = {}
    for i = #dl, 1, -1 do
        local e = dl[i]
        if not catFilter or e.cat == catFilter then
            filtered[#filtered + 1] = e
            if #filtered >= count then break end
        end
    end
    if #filtered == 0 then
        print("|cff00ff00[EDM]|r No entries" .. (catFilter and (" for category " .. catFilter) or "") .. ".")
        return
    end
    print("|cff00ff00[EDM Debug Log — " .. #filtered .. " entries]|r")
    for i = #filtered, 1, -1 do
        local e = filtered[i]
        local cat = Utils.DebugCategories[e.cat] or Utils.DebugCategories.CORE
        print("  " .. cat.color .. "[" .. e.time .. " " .. e.cat .. "]|r " .. e.msg)
    end
end

-- Get spell info with caching — uses multiple WoW APIs with fallbacks
local spellCache = {}
local spellLoadRequested = {}

function Utils.GetSpellInfo(spellId)
    if not spellId then return nil end
    if issecretvalue and issecretvalue(spellId) then return nil end

    -- Return cached result
    if spellCache[spellId] then
        return spellCache[spellId]
    end

    local name, icon

    -- Method 1: C_Spell.GetSpellInfo (11.0+ returns table)
    if C_Spell and C_Spell.GetSpellInfo then
        local result = C_Spell.GetSpellInfo(spellId)
        if result then
            name = result.name
            icon = result.iconID
        end
    end

    -- Method 2: C_Spell.GetSpellName + GetSpellTexture (simpler APIs, often work when GetSpellInfo doesn't)
    if not name and C_Spell then
        if C_Spell.GetSpellName then
            name = C_Spell.GetSpellName(spellId)
        end
        if C_Spell.GetSpellTexture then
            icon = icon or C_Spell.GetSpellTexture(spellId)
        end
    end

    -- Method 3: Legacy GetSpellInfo global (Classic / compat shim)
    if not name and GetSpellInfo then
        local n, _, ic = GetSpellInfo(spellId)
        name = n
        icon = icon or ic
    end

    if name then
        spellCache[spellId] = { name = name, icon = icon }
        return spellCache[spellId]
    end

    -- Method 4: Request async load — next call will find it cached by the client
    if C_Spell and C_Spell.RequestLoadSpellData and not spellLoadRequested[spellId] then
        spellLoadRequested[spellId] = true
        C_Spell.RequestLoadSpellData(spellId)
    end

    return nil
end

-- Get current instance info
function Utils.GetInstanceInfo()
    local name, instanceType, difficultyID, difficultyName, maxPlayers,
          dynamicDifficulty, isDynamic, instanceID, instanceGroupSize, LfgDungeonID = GetInstanceInfo()

    return {
        name = name,
        type = instanceType,
        difficultyID = difficultyID,
        difficultyName = difficultyName,
        maxPlayers = maxPlayers,
        instanceID = instanceID,
        isRaid = instanceType == "raid",
        isDungeon = instanceType == "party",
        isPvP = instanceType == "pvp" or instanceType == "arena",
    }
end

-- ══════════════════════════════════════════════════════════════════════════
-- NICKNAME RESOLUTION (NickTag-1.0 from the nickname lib, TRP3, fallback to name)
-- ══════════════════════════════════════════════════════════════════════════

-- Cache to avoid repeated lookups per frame
local nicknameCache = {}
local nicknameCacheTime = {}
local NICKNAME_CACHE_TTL = 5  -- re-check every 5 seconds

function Utils.ClearNicknameCache()
    wipe(nicknameCache)
    wipe(nicknameCacheTime)
end

-- Resolve a display name for a player.
-- Priority: 1) NickTag  2) TRP3  3) original name
-- Parameters:
--   name     - character name (possibly server-qualified "Name-Realm")
--   guid     - player GUID (optional)
-- Returns: displayName (string), isNickname (bool)
-- Compare two names either of which may be a SecretValue.
--
-- `==` on a secret string RAISES rather than returning false, and three of
-- these sat in the bar render path: one throw there takes out the whole
-- window for the rest of the fight, exactly the way it once took out the
-- tooltip. Secrecy is tested FIRST, before any comparison including against
-- nil, because that test is the only operation guaranteed not to raise.
--
-- Where either side cannot be read the answer is "not known to be the same",
-- which is the safe result for every caller here: a highlight simply does not
-- appear, instead of an error.
function Utils.IsSameName(a, b)
    if issecretvalue and (issecretvalue(a) or issecretvalue(b)) then return false end
    if a == nil or b == nil then return false end
    return a == b
end

-- The name a player is shown by, without the realm.
--
-- The reference meter runs every name through one function that takes the GUID
-- as well, and does it differently on Forever: there the meter hands out
-- "Name Realm" with a space, which Ambiguate does not recognise (it looks for a
-- hyphen), so the bar read "Lgb Tqp" while the footer, which uses the player's
-- own name, read "Lgb". Asking by GUID gets the plain name; failing that, the
-- first word of the name is it.
--
-- Safe for SecretValues: a secret name is never inspected, only passed on. May
-- return a secret string, but only for a name that was secret already: callers
-- with a readable name go on to concatenate it.
function Utils.RemoveRealmName(unitName, guid)
    if unitName == nil then return unitName end
    -- "Remove Realm Name" off: the name is shown as the game gives it.
    local db = EDM.db and EDM.db.profile
    if db and db.display and db.display.removeRealm == false then return unitName end
    local nameSecret = issecretvalue and issecretvalue(unitName)

    if EDM.isForever then
        -- Both calls accept secret arguments and may answer with a secret, as
        -- they do for the reference: that is still the first name, and it shows.
        local function firstName(fn, arg)
            if not (fn and arg) then return nil end
            local ok, first = pcall(fn, arg)
            if not ok or type(first) ~= "string" then return nil end
            if issecretvalue and issecretvalue(first) then
                return nameSecret and first or nil
            end
            if first ~= "" then return first end
            return nil
        end
        local first = firstName(UnitNameFromGUID, guid) or firstName(UnitName, unitName)
        if first then return first end
        if nameSecret then return unitName end
        return (strsplit(" ", unitName))
    end

    if Ambiguate then
        local ok, short = pcall(Ambiguate, unitName, "short")
        if ok and short then return short end
    end
    if nameSecret then return unitName end
    return (unitName:gsub("%-.*", ""))
end

-- Whether a table from the meter really refuses to be read. issecrettable does not
-- say that: it is also true for a table whose flags only make what it hands out
-- secret, and those read normally. The reference reads them without asking. Taking
-- every such table for unreadable emptied the windows for the whole fight.
function Utils.IsUnreadableTable(t)
    if t == nil then return true end
    return not (pcall(function() return t[1] end))
end

-- The duration of a meter session as a plain number, or nil when the game keeps
-- it secret everywhere. As the reference does for its timer: the running sessions
-- answer through GetSessionDurationSeconds, an old fight through the session list.
function Utils.SessionDuration(session, sessionType, sessionId)
    local function plain(v)
        if v == nil or (issecretvalue and issecretvalue(v)) then return nil end
        return tonumber(v)
    end
    local raw = session and session.durationSeconds
    if not (issecretvalue and issecretvalue(raw)) then return plain(raw) end
    if not C_DamageMeter then return nil end
    if sessionId then
        if not C_DamageMeter.GetAvailableCombatSessions then return nil end
        local ok, list = pcall(C_DamageMeter.GetAvailableCombatSessions)
        if not ok or type(list) ~= "table" then return nil end
        for _, s in ipairs(list) do
            local id = s.sessionID
            if not (issecretvalue and issecretvalue(id)) and id == sessionId then
                return plain(s.durationSeconds)
            end
        end
        return nil
    end
    if sessionType == nil or not C_DamageMeter.GetSessionDurationSeconds then return nil end
    local ok, secs = pcall(C_DamageMeter.GetSessionDurationSeconds, sessionType)
    if ok then return plain(secs) end
    return nil
end

-- Every chat line goes through here. The global SendChatMessage was deprecated in
-- 11.2 in favour of C_ChatInfo.SendChatMessage and is only a fallback that a client
-- may not load; calling it bare made the report fail there.
--
-- `index` is the line's place in a report: lines go out 0.2 seconds apart, like the
-- reference, so a long one is not cut off by the server's flood limit. Say, yell and
-- channels are the exception: in the open world the game only takes them straight
-- from a click, and a timer is none.
--
-- Party and raid turn into the instance chat inside a group made by the group
-- finder, where the other two reach nobody.
function Utils.SendChatLine(msg, channel, target, index)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not send then return end
    if (channel == "PARTY" or channel == "RAID") and LE_PARTY_CATEGORY_INSTANCE and GetNumGroupMembers then
        local ok, n = pcall(GetNumGroupMembers, LE_PARTY_CATEGORY_INSTANCE)
        if ok and type(n) == "number" and n > 0 then channel = "INSTANCE_CHAT" end
    end
    local function go()
        local ok, err = pcall(send, msg, channel, nil, target)
        if not ok then Utils.LogError("REPORT", "chat: " .. tostring(err)) end
    end
    local needsClick = channel == "SAY" or channel == "YELL" or channel == "CHANNEL"
    if needsClick or not index or index <= 1 then
        go()
    else
        C_Timer.After((index - 1) * 0.2, go)
    end
end

function Utils.GetDisplayName(name, guid)
    if not name or name == "" then return "Unknown", false end

    local shortName = Utils.RemoveRealmName(name, guid)
    -- Fallback: manual realm strip if the above returned nothing usable
    if not shortName or shortName == "" then
        shortName = name:match("^([^%-]+)") or name
    end

    -- Check EDM setting (EDM is the addon table from file scope)
    local db = EDM and EDM.db and EDM.db.profile
    if db and db.display and db.display.useNicknames == false then
        return shortName, false
    end

    -- Check cache
    local now = GetTime()
    if nicknameCache[shortName] and nicknameCacheTime[shortName] and (now - nicknameCacheTime[shortName]) < NICKNAME_CACHE_TTL then
        local cached = nicknameCache[shortName]
        if cached == "" then return shortName, false end
        return cached, true
    end

    local nickname = nil

    -- NickTag-1.0 (nickname library)
    local NickTag = LibStub and LibStub("NickTag-1.0", true)
    if NickTag and NickTag.GetNickname then
        local ok, nick = pcall(NickTag.GetNickname, NickTag, shortName, false, true)
        if ok and nick and type(nick) == "string" and nick ~= "" and #nick >= 2 and #nick <= 20 then
            nickname = nick
        end
    end

    -- Cache result
    nicknameCache[shortName] = nickname or ""
    nicknameCacheTime[shortName] = now

    if nickname then
        return nickname, true
    end
    return shortName, false
end


-- Locale-aware font helper. Resolves to a font that can render the
-- current addon-language's glyphs (Cyrillic/CJK/etc.) with Western-Latin
-- as last-resort fallback. Defined globally + on Utils for short calls.
function Utils.GetFont()
    if EDM.GetLocaleFont then return EDM.GetLocaleFont() end
    return _G.STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
end
_G.EDM_F = Utils.GetFont
_G.EDM_SF = Utils.SafeSetFont

-- SetGradient compatibility wrapper (Retail 10.0+ uses 2×CreateColor; Classic uses 7 loose args)
-- Usage: EDM_SG(texture, orientation, r1, g1, b1, a1, r2, g2, b2, a2)
-- Auto-detect at first call: try new API, fall back to old if it errors.
local _gradientMode -- nil = unknown, "new" = CreateColor, "old" = 7-arg
function Utils.SafeSetGradient(tex, orientation, r1, g1, b1, a1, r2, g2, b2, a2)
    if not tex then return end
    r1, g1, b1, a1 = r1 or 0, g1 or 0, b1 or 0, a1 or 1
    r2, g2, b2, a2 = r2 or 0, g2 or 0, b2 or 0, a2 or 1
    if _gradientMode == "new" then
        tex:SetGradient(orientation, CreateColor(r1, g1, b1, a1), CreateColor(r2, g2, b2, a2))
    elseif _gradientMode == "old" then
        tex:SetGradient(orientation, r1, g1, b1, r2, g2, b2)
    else
        -- First call: probe which API signature works
        if CreateColor then
            local ok = pcall(tex.SetGradient, tex, orientation, CreateColor(r1, g1, b1, a1), CreateColor(r2, g2, b2, a2))
            if ok then
                _gradientMode = "new"
                return
            end
        end
        -- Try old 7-arg form
        local ok = pcall(tex.SetGradient, tex, orientation, r1, g1, b1, r2, g2, b2)
        if ok then
            _gradientMode = "old"
        end
    end
end
_G.EDM_SG = Utils.SafeSetGradient
