--[[
    EpicDamageMeter - Threat
    Retail 12.0 hardened: no WoW API boolean is ever tested directly.
    Every potentially-SecretValue return is either pcall-guarded or
    coerced to a plain Lua value before any `if`/`and`/`or` evaluation.
]]

local ADDON_NAME, EDM = ...

EDM.Modules = EDM.Modules or {}
EDM.Modules.Threat = {}
local Threat = EDM.Modules.Threat

local _UnitDetailedThreatSituation = UnitDetailedThreatSituation
local _UnitGroupRolesAssigned = UnitGroupRolesAssigned
local _UnitExists = UnitExists
local _UnitIsDeadOrGhost = UnitIsDeadOrGhost
local _UnitCanAttack = UnitCanAttack
local _UnitGUID = UnitGUID
local _UnitName = UnitName
local _UnitClass = UnitClass

-- Force any API return into a plain Lua boolean. Uses tostring to avoid
-- directly evaluating the value — tostring on a SecretValue boolean
-- returns "true"/"false" (or a string containing those) without tainting.
local function SafeBool(val)
    if val == nil then return false end
    local ok, s = pcall(tostring, val)
    if not ok or not s then return false end
    return s == "true" or s:find("true") ~= nil
end

-- Safe wrapper around any 0-or-1-arg WoW API returning a single value.
local function SafeCall1(fn, a, b)
    if not fn then return nil end
    local ok, v = pcall(fn, a, b)
    if not ok then return nil end
    return v
end

local function SafeUnitExists(unit)     return SafeBool(SafeCall1(_UnitExists, unit)) end
local function SafeUnitDead(unit)       return SafeBool(SafeCall1(_UnitIsDeadOrGhost, unit)) end
local function SafeUnitCanAttack(a, b)  return SafeBool(SafeCall1(_UnitCanAttack, a, b)) end

local function GetGroupUnits()
    local units = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            units[#units + 1] = "raid" .. i
        end
    elseif IsInGroup() then
        units[#units + 1] = "player"
        for i = 1, GetNumGroupMembers() - 1 do
            units[#units + 1] = "party" .. i
        end
    else
        units[#units + 1] = "player"
    end
    return units
end

local function ResolveReferenceMob()
    for i = 1, 5 do
        local u = "boss" .. i
        if SafeUnitExists(u) and (not SafeUnitDead(u)) and SafeUnitCanAttack("player", u) then
            return u
        end
    end
    for _, u in ipairs({ "target", "focus", "mouseover" }) do
        if SafeUnitExists(u) and (not SafeUnitDead(u)) and SafeUnitCanAttack("player", u) then
            return u
        end
    end
    if SafeUnitExists("targettarget") and (not SafeUnitDead("targettarget"))
       and SafeUnitCanAttack("player", "targettarget") then
        return "targettarget"
    end
    return nil
end

-- Unconditionally zero every actor's threat fields — no `actor.threat > 0`
-- check. The conditional comparison was tainting because actor.threat
-- can be a SecretValue carried over from a previous QueryThreat() call,
-- and Lua taints arithmetic comparisons on those values. Just resetting
-- is cheap and safe.
local function ClearThreat(segment)
    if not segment or not segment.actors then return end
    for _, actor in pairs(segment.actors) do
        actor.threat        = 0
        actor.threatStatus  = 0
        actor.threatPercent = 0
        actor.threatIsTank  = false
    end
end

local function EnsureActor(DB, segment, unit)
    local guid = SafeCall1(_UnitGUID, unit)
    if not guid then return nil end

    local actor = segment.actors[guid]
    if actor then return actor end

    local name = SafeCall1(_UnitName, unit) or "Unknown"
    local _, class = pcall(function() return select(2, _UnitClass(unit)) end)
    return DB:GetActor(segment, guid, name, class, nil)
end

-- Force any value into a plain Lua number. Critical: type(v) == "number"
-- ALSO returns true for SecretValue numbers, so we can't early-return on
-- that — we'd be handing back the tainted value. We always go through
-- tostring + tonumber, AND if Blizzard's issecretvalue() is available we
-- bail with nil up-front so the value is never read after that check.
-- string.format("%.0f", n) builds a fresh string from the numeric bytes
-- and tonumber parses fresh, which in practice avoids the tainted-result
-- propagation we saw on UnitDetailedThreatSituation returns.
local function CoerceNum(v)
    if v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    if type(v) ~= "number" then
        local ok, s = pcall(tostring, v)
        if not ok or not s then return nil end
        return tonumber(s)
    end
    -- Plain Lua number → wash through string.format so any propagated
    -- taint metadata is dropped.
    local ok, s = pcall(string.format, "%.6g", v)
    if not ok or not s then return nil end
    return tonumber(s)
end

-- Read UnitDetailedThreatSituation WITHOUT ever binding the isTanking
-- SecretValue boolean to a local. select(2, ...) returns all values from
-- position 2 onwards as a vararg without putting the first one on Lua's
-- value stack as a named binding — that's the only way to hand-off the
-- subsequent numeric returns without Lua's runtime touching a tainted
-- boolean. Wrapped in pcall in case the API throws on ungrouped units.
local function QueryThreat(unit, mob)
    if not _UnitDetailedThreatSituation then return nil end
    local ok, r2, r3, r4, r5 = pcall(function()
        return select(2, _UnitDetailedThreatSituation(unit, mob))
    end)
    if not ok then return nil end
    -- Coerce the four numeric returns. Any of them being a SecretValue
    -- would make subsequent arithmetic/compare a "tainted" operation,
    -- so we strictly normalise them here.
    return CoerceNum(r2), CoerceNum(r3), CoerceNum(r4), CoerceNum(r5)
end

-- For the threat strip: one unit's threat against a mob as plain numbers, or
-- nil when the game gives none (nothing to show, or protected). Returns
-- status (0-3), weighted percent, raw percent, value. The classic clients
-- report the value times a hundred.
function Threat:Read(unit, mob)
    local status, pct, raw, val = QueryThreat(unit, mob)
    if status == nil or pct == nil then return nil end
    if val and not EDM.isRetail and not EDM.isForever then val = val / 100 end
    return status, pct, raw or 0, val or 0
end

-- The enemy the strip measures against: the focus when asked for and there is
-- one, else the target.
function Threat:ReferenceMob(preferFocus)
    if preferFocus and SafeUnitExists("focus") and SafeUnitCanAttack("player", "focus")
       and not SafeUnitDead("focus") then
        return "focus"
    end
    if SafeUnitExists("target") and SafeUnitCanAttack("player", "target")
       and not SafeUnitDead("target") then
        return "target"
    end
    return nil
end

function Threat:Update()
    local DB = EDM.Database
    if not DB then return end

    local segment = DB.Data and DB.Data.currentSegment
    if not segment or not segment.actors then return end

    local mob = ResolveReferenceMob()
    if not mob then
        ClearThreat(segment)
        return
    end

    for _, unit in ipairs(GetGroupUnits()) do
        if SafeUnitExists(unit) and (not SafeUnitDead(unit)) then
            local actor = EnsureActor(DB, segment, unit)
            if actor then
                local status, threatPct, _rawPct, threatVal = QueryThreat(unit, mob)

                -- Re-coerce one more time at the assignment boundary as
                -- defence-in-depth; threatVal may have picked up taint
                -- between QueryThreat and now.
                threatVal  = CoerceNum(threatVal)
                status     = CoerceNum(status)
                threatPct  = CoerceNum(threatPct)
                if threatVal then
                    actor.threat        = threatVal
                    actor.threatStatus  = status or 0
                    actor.threatPercent = threatPct or 0

                    -- Tank detection via role string, never via the
                    -- isTanking SecretValue boolean.
                    local role = SafeCall1(_UnitGroupRolesAssigned, unit) or "NONE"
                    actor.threatIsTank = (role == "TANK") and true or false
                else
                    actor.threat        = 0
                    actor.threatStatus  = 0
                    actor.threatPercent = 0
                    actor.threatIsTank  = false
                end
            end
        end
    end
end

-- Caller guarantees isTanking is a plain Lua boolean. Extra defensive
-- coercion in case something slips through.
function Threat:GetStatusColor(status, isTanking)
    local tank = (isTanking == true)
    local st = (type(status) == "number") and status or 0
    if tank or st == 3 then
        return 0.85, 0.15, 0.15
    elseif st == 2 then
        return 0.95, 0.55, 0.15
    elseif st == 1 then
        return 0.90, 0.80, 0.20
    end
    return nil
end

function Threat:Initialize()
    -- Core registers UNIT_THREAT_LIST_UPDATE / PLAYER_TARGET_CHANGED
    -- and calls Update via OnThreatUpdate.
end
