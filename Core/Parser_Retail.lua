--[[
    EpicDamageMeter - Parser (Retail extensions)
    Extends Parser_Classic.lua with Retail-specific GUID tracking:
    arena opponents, nameplate scanning, BG detection, SecretValue guards.
    The combat-log handlers it inherits are dead weight here — see below.
]]

local ADDON_NAME, EDM = ...
if not EDM.useMeterAPI then return end  -- see EDM.useMeterAPI in Constants

-- IMPORTANT: Do NOT replace EDM.Parser entirely!
-- Parser_Classic.lua loads first and defines the GUID/pet/roster helpers this
-- file builds on. We extend that table and selectively override the
-- GUID-tracking functions with Retail-specific versions (arena, nameplate, BG).
--
-- Its CLEU handler (OnCombatLogEvent, ProcessDamage, …) never runs on this
-- client: addons lost the combat log in 12.0 (see EDM.hasCombatLog), and
-- Core_Classic.lua — the only thing that would have registered it — returns
-- early on Retail. Every number here comes from C_DamageMeter, totals via
-- Core:SyncFromDamageMeter and per-spell lists via Core:SyncSpellBreakdown.
-- Do not assume the database is being fed from the combat log on Retail.
EDM.Parser = EDM.Parser or {}
local Parser = EDM.Parser
local Utils = EDM.Utils

local pairs = pairs
local strsplit = strsplit
local wipe = wipe
local UnitGUID = UnitGUID
local UnitName = UnitName
local IsInRaid = IsInRaid
local IsInGroup = IsInGroup

-- 12.0 Secret Value guard; fall back to a stub on older clients
local issecretvalue = issecretvalue or function() return false end

-- Safe wrappers: returns nil when the value is tainted/secret
local function SafeGUID(unit)
    local ok, guid = pcall(UnitGUID, unit)
    if not ok or not guid or issecretvalue(guid) then return nil end
    return guid
end

local function SafeName(unit)
    local ok, name = pcall(UnitName, unit)
    if not ok or not name or issecretvalue(name) then return nil end
    return name
end

local playerGUID = nil
local playerName = nil
local groupGUIDs = {}
local petOwners = {}
local ownerPets = {}
local guidTypeCache = {}
-- specIconID → GUID cache for PvP (arena/BG) where sourceGUID may be SecretValue
local specIconGuidCache = {}

-- ============================================================================
-- Event registration — Midnight 12.0 API
-- ============================================================================
-- See Core_Retail.lua. We use EventRegistry:RegisterFrameEventAndCallback;
-- callback signature is function(ownerID, ...args) — no event-name arg.
local PARSER_EVENT_OWNER = "EpicDamageMeter_Parser"
Parser._eventOwner = PARSER_EVENT_OWNER

local function OnRosterChange(...) Parser:UpdateGroupGUIDs() end
local function OnUnitPetChange(...) Parser:UpdatePetMapping(...) end
local function OnNamePlateAdded(unit)
    if unit then
        local guid = SafeGUID(unit)
        local name = SafeName(unit)
        if guid and name and not groupGUIDs[guid] then
            local isEnemy = UnitCanAttack("player", unit)
            groupGUIDs[guid] = { name = name, type = isEnemy and "enemy" or "player", owner = nil }
            guidTypeCache[guid] = isEnemy and "enemy" or "player"
        end
    end
end

if EventRegistry and EventRegistry.RegisterFrameEventAndCallback then
    EventRegistry:RegisterFrameEventAndCallback("GROUP_ROSTER_UPDATE",
        function(_, ...) OnRosterChange(...) end, PARSER_EVENT_OWNER)
    EventRegistry:RegisterFrameEventAndCallback("PLAYER_ENTERING_WORLD",
        function(_, ...) OnRosterChange(...) end, PARSER_EVENT_OWNER)
    EventRegistry:RegisterFrameEventAndCallback("ZONE_CHANGED_NEW_AREA",
        function(_, ...) OnRosterChange(...) end, PARSER_EVENT_OWNER)
    EventRegistry:RegisterFrameEventAndCallback("ARENA_OPPONENT_UPDATE",
        function(_, ...) OnRosterChange(...) end, PARSER_EVENT_OWNER)
    EventRegistry:RegisterFrameEventAndCallback("UNIT_PET",
        function(_, ...) OnUnitPetChange(...) end, PARSER_EVENT_OWNER)
    EventRegistry:RegisterFrameEventAndCallback("NAME_PLATE_UNIT_ADDED",
        function(_, unit) OnNamePlateAdded(unit) end, PARSER_EVENT_OWNER)
end

function Parser:Initialize()
    playerGUID = UnitGUID("player")
    playerName = UnitName("player")

    self:UpdateGroupGUIDs()
    -- Events were registered at file load via EventRegistry (see block above).
end

-- No-op kept for API compatibility.
function Parser:RegisterEvents()
    -- Intentionally empty — see Parser._eventFrame setup at file scope.
end

function Parser:UpdateGroupGUIDs()
    wipe(groupGUIDs)
    wipe(guidTypeCache)

    -- player info may have been nil at addon load, refresh each time
    local pGUID = UnitGUID("player")
    local pName = UnitName("player")

    if pGUID then playerGUID = pGUID end
    if pName then playerName = pName end

    if pGUID and playerName then
        groupGUIDs[pGUID] = { name = playerName, type = "player", owner = nil }
        guidTypeCache[pGUID] = "player"
    end

    self:AddPetForUnit("pet", pGUID)

    local inRaid = IsInRaid()
    local inParty = IsInGroup() and not inRaid
    local inArena = false
    if IsActiveBattlefieldArena then
        inArena = IsActiveBattlefieldArena()
    elseif C_PvP and C_PvP.IsActiveBattlefield then
        inArena = C_PvP.IsActiveBattlefield()
    end

    -- Detect battleground (non-arena PvP instance)
    local inBattleground = false
    local instanceType = select(2, IsInInstance())
    if instanceType == "pvp" then
        inBattleground = true
    end

    if inRaid then
        self:ScanRaid()
    elseif inParty then
        self:ScanParty()
    end

    if inArena then
        self:ScanArena()
    end

    -- In battlegrounds, also scan nameplates for opponent GUIDs
    if inBattleground then
        self:ScanBattlegroundNameplates()
    end

    Utils.DebugCat("PARSER", "Group GUIDs updated:", self:GetGroupCount())
end

function Parser:ScanRaid()
    for i = 1, 40 do
        local unit = "raid" .. i
        local guid = UnitGUID(unit)
        if guid then
            local name = UnitName(unit)
            if name then
                groupGUIDs[guid] = { name = name, type = "player", owner = nil }
                guidTypeCache[guid] = "player"
                self:AddPetForUnit("raidpet" .. i, guid)
            end
        end
    end
end

function Parser:ScanParty()
    for i = 1, 4 do
        local unit = "party" .. i
        local guid = UnitGUID(unit)
        if guid then
            local name = UnitName(unit)
            if name then
                groupGUIDs[guid] = { name = name, type = "player", owner = nil }
                guidTypeCache[guid] = "player"
                self:AddPetForUnit("partypet" .. i, guid)
            end
        end
    end
end

function Parser:ScanArena()
    for i = 1, 5 do
        local unit = "arena" .. i
        local ok, guid = pcall(UnitGUID, unit)
        if ok and guid and not issecretvalue(guid) then
            local name = UnitName(unit)
            if name and not issecretvalue(name) then
                groupGUIDs[guid] = { name = name, type = "player", owner = nil }
                guidTypeCache[guid] = "player"
            end

            local petUnit = "arenapet" .. i
            local petOk, petGUID = pcall(UnitGUID, petUnit)
            if petOk and petGUID and not issecretvalue(petGUID) then
                self:AddPetForUnit(petUnit, guid)
            end
        end
    end
end

function Parser:AddPetForUnit(petUnit, ownerGUID)
    if not ownerGUID or issecretvalue(ownerGUID) then return end
    local petGUID = SafeGUID(petUnit)
    if petGUID then
        local petName = SafeName(petUnit) or "Pet"
        groupGUIDs[petGUID] = { name = petName, type = "pet", owner = ownerGUID }
        guidTypeCache[petGUID] = "pet"

        petOwners[petGUID] = ownerGUID
        ownerPets[ownerGUID] = ownerPets[ownerGUID] or {}
        ownerPets[ownerGUID][petGUID] = true
    end
end

-- WoW 12.0: compound tokens like "raid1pet" are invalid — must be "raidpet1".
local function GetPetUnit(ownerUnit)
    if ownerUnit == "player" then return "pet" end
    local prefix, index = ownerUnit:match("^(%a+)(%d+)$")
    if prefix and index then
        return prefix .. "pet" .. index
    end
    return nil
end

function Parser:UpdatePetMapping(unit)
    if not unit then return end

    local ownerGUID = SafeGUID(unit)
    if not ownerGUID then return end

    local petUnit = GetPetUnit(unit)
    if not petUnit then return end
    local petGUID = SafeGUID(petUnit)

    if petGUID then
        local petName = SafeName(petUnit) or "Pet"
        groupGUIDs[petGUID] = { name = petName, type = "pet", owner = ownerGUID }
        guidTypeCache[petGUID] = "pet"
        petOwners[petGUID] = ownerGUID
        ownerPets[ownerGUID] = ownerPets[ownerGUID] or {}
        ownerPets[ownerGUID][petGUID] = true
    end
end

function Parser:GetGroupCount()
    local count = 0
    for _ in pairs(groupGUIDs) do
        count = count + 1
    end
    return count
end

function Parser:IsInGroup(guid)
    if not guid then return false end

    if groupGUIDs[guid] then
        return true
    end

    -- Late-discovered pets: if we recorded an owner earlier, adopt into groupGUIDs
    local guidType = self:GetGUIDType(guid)
    if guidType == "Pet" or guidType == "Creature" then
        local ownerGUID = petOwners[guid]
        if ownerGUID and groupGUIDs[ownerGUID] then
            local name = self:GetNameFromGUID(guid)
            groupGUIDs[guid] = { name = name or "Pet", type = "pet", owner = ownerGUID }
            guidTypeCache[guid] = "pet"
            return true
        end
    end

    return false
end

function Parser:GetGUIDType(guid)
    if not guid then return nil end
    if guidTypeCache[guid] then return guidTypeCache[guid] end

    local guidType = strsplit("-", guid)
    guidTypeCache[guid] = guidType
    return guidType
end

function Parser:GetClass(guid)
    if not guid then return "UNKNOWN" end

    local info = Utils.GetPlayerInfo(guid)
    if info and info.class and info.class ~= "UNKNOWN" then
        return info.class
    end

    -- Fall back to the pet's owner class so pet bars get coloured correctly
    if guidTypeCache[guid] == "pet" or (groupGUIDs[guid] and groupGUIDs[guid].type == "pet") then
        local ownerGUID = petOwners[guid]
        if ownerGUID then
            local ownerInfo = Utils.GetPlayerInfo(ownerGUID)
            if ownerInfo and ownerInfo.class then
                return ownerInfo.class
            end
        end
    end

    return "UNKNOWN"
end

function Parser:GetNameFromGUID(guid)
    if groupGUIDs[guid] then
        return groupGUIDs[guid].name
    end
    return nil
end

function Parser:GetPetOwner(petGUID)
    return petOwners[petGUID]
end

function Parser:SetPetOwner(petGUID, ownerGUID)
    petOwners[petGUID] = ownerGUID
    if ownerGUID then
        ownerPets[ownerGUID] = ownerPets[ownerGUID] or {}
        ownerPets[ownerGUID][petGUID] = true
    end
end

-- If pet-merge is enabled and we have an owner, rewrite source to the owner
function Parser:GetEffectiveSource(sourceGUID, sourceName, sourceFlags)
    local mergePets = EDM.db and EDM.db.profile and EDM.db.profile.combat and EDM.db.profile.combat.mergePlayerPets
    if mergePets then
        local ownerGUID = petOwners[sourceGUID]
        if ownerGUID and groupGUIDs[ownerGUID] then
            local ownerInfo = groupGUIDs[ownerGUID]
            return ownerGUID, ownerInfo.name, sourceFlags
        end
    end
    return sourceGUID, sourceName, sourceFlags
end

function Parser:RefreshGroup()
    self:UpdateGroupGUIDs()
end

function Parser:GetGroupMembers()
    local members = {}
    for guid, info in pairs(groupGUIDs) do
        table.insert(members, {
            guid = guid,
            name = info.name,
            type = info.type,
            owner = info.owner
        })
    end
    return members
end

-- Cache a specIconID → GUID mapping (used in PvP where GUIDs may be SecretValues)
function Parser:CacheSpecIcon(specIconID, guid)
    if issecretvalue and issecretvalue(specIconID) then return end
    if specIconID and guid then
        specIconGuidCache[specIconID] = guid
    end
end

function Parser:GetGUIDFromSpecIcon(specIconID)
    if issecretvalue and issecretvalue(specIconID) then return nil end
    return specIconID and specIconGuidCache[specIconID] or nil
end

-- Check if we're currently in a PvP restriction state (12.0+)
function Parser:IsInPvPRestriction()
    if C_RestrictedActions and C_RestrictedActions.GetAddOnRestrictionState and Enum and Enum.AddOnRestrictionType then
        local ok, state = pcall(C_RestrictedActions.GetAddOnRestrictionState, Enum.AddOnRestrictionType.PvPMatch)
        if ok and state and state > 0 then
            return true
        end
    end
    return false
end

-- Scan BG opponents via nameplates (arena opponents are handled in ScanArena)
function Parser:ScanBattlegroundNameplates()
    if not C_NamePlate or not C_NamePlate.GetNamePlates then return end
    local ok, plates = pcall(C_NamePlate.GetNamePlates)
    if not ok or type(plates) ~= "table" then return end

    for _, np in ipairs(plates) do
        local u = np and np.namePlateUnitToken
        if u then
            local name = UnitName(u)
            local guid = UnitGUID(u)
            if name and guid and not issecretvalue(name) and not issecretvalue(guid) then
                if not groupGUIDs[guid] then
                    local isEnemy = UnitCanAttack("player", u)
                    groupGUIDs[guid] = { name = name, type = isEnemy and "enemy" or "player", owner = nil }
                    guidTypeCache[guid] = isEnemy and "enemy" or "player"
                end
            end
        end
    end
end

-- NOTE: OnCombatLogEvent is intentionally NOT defined here.
-- Parser_Classic.lua's CLEU handler survives and feeds the database during PvE.
-- CLEU is only restricted during PvP (arena/BG) on 12.0 — PvE CLEU works normally.
-- In PvP, Parser_Classic's safeNum() returns nil for SecretValues, so those events
-- are silently skipped — no errors, no bad data. This gives us the best of both worlds:
--   PvE: CLEU → database (instant, accurate)  +  C_DamageMeter (live rendering)
--   PvP: C_DamageMeter only (SecretValue-safe rendering)
