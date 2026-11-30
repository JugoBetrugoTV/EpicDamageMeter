--[[
    EpicDamageMeter - Parser (CLEU)
    Parses COMBAT_LOG_EVENT_UNFILTERED into actor records.
    Damage/healing/deaths/interrupts/dispels + pet ownership resolution.
]]

local ADDON_NAME, EDM = ...

EDM.Parser = {}
local Parser = EDM.Parser
local C = EDM.Constants
local Utils = EDM.Utils
local DB = EDM.Database

-- 12.0+ Secret Value guard
local issecretvalue = issecretvalue or function() return false end

-- Safely extract a plain number from a potentially SecretValue.
-- Returns nil if the value is secret or not a number.
local function safeNum(val)
    if val == nil then return nil end
    if issecretvalue(val) then return nil end
    local ok, n = pcall(tonumber, val)
    if ok and n then return n end
    return nil
end

local playerGUID, playerName
local groupGUIDs  = {}
local petOwners   = {}
local ownerPets   = {}
local guidTypeCache = {}
-- Group members currently assigned the TANK role (drives the monk-stagger
-- damage-taken rule; role API is guarded — it doesn't exist on every client).
local tankGUIDs = {}
-- Whether the player is inside an instance. Overkill is only subtracted from
-- damage while instanced, matching the reference meter.
local isInInstance = false
-- specIconID → GUID cache for PvP where sourceGUID may be secret
local specIconGuidCache = {}

function Parser:Initialize()
    playerGUID = UnitGUID("player")
    playerName = UnitName("player")

    self:UpdateGroupGUIDs()
    self:RegisterEvents()
end

function Parser:RegisterEvents()
    local frame = CreateFrame("Frame")

    -- ARENA_OPPONENT_UPDATE in particular is registered while entering an
    -- arena, which is exactly when 12.0 protects RegisterEvent.
    Utils.SafeRegisterEvents(frame,
        "GROUP_ROSTER_UPDATE",
        "UNIT_PET",
        "PLAYER_ENTERING_WORLD",
        "ZONE_CHANGED_NEW_AREA",
        "ARENA_OPPONENT_UPDATE")

    frame:SetScript("OnEvent", function(_, event, ...)
        if event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
            Parser:UpdateGroupGUIDs()
        elseif event == "UNIT_PET" then
            Parser:UpdatePetMapping(...)
        elseif event == "ARENA_OPPONENT_UPDATE" then
            Parser:UpdateGroupGUIDs()
        end
    end)
end

-- Record whether `unit` currently has the TANK role assigned.
local function updateTankCache(unit, guid)
    if not guid then return end
    if UnitGroupRolesAssigned then
        local ok, role = pcall(UnitGroupRolesAssigned, unit)
        if ok and role == "TANK" then
            tankGUIDs[guid] = true
        end
    end
end

function Parser:UpdateGroupGUIDs()
    wipe(groupGUIDs)
    wipe(guidTypeCache)
    wipe(tankGUIDs)
    isInInstance = IsInInstance() and true or false

    -- refresh — may have been nil at addon load
    playerGUID = UnitGUID("player")
    playerName = UnitName("player")

    if playerGUID and playerName then
        groupGUIDs[playerGUID] = { name = playerName, type = "player", owner = nil }
        guidTypeCache[playerGUID] = "player"
        updateTankCache("player", playerGUID)
    end

    self:AddPetForUnit("player", playerGUID)

    -- Two fallbacks for tank detection, both taken from the reference:
    --   1. Solo (no assigned roles): derive it from the current spec. Skipped
    --      on TBC, where the spec-role lookup isn't meaningful.
    --   2. A manual override, which is the only way to get tank tracking on
    --      clients that have no role assignment at all (Classic Era, TBC).
    if playerGUID and not tankGUIDs[playerGUID] and not IsInGroup() and not EDM.isTBC then
        if GetSpecialization and GetSpecializationRole then
            local ok, spec = pcall(GetSpecialization)
            if ok and spec and spec ~= 0 then
                local okRole, role = pcall(GetSpecializationRole, spec)
                if okRole and role == "TANK" then
                    tankGUIDs[playerGUID] = true
                end
            end
        end
    end
    if playerGUID and EDM.db and EDM.db.profile and EDM.db.profile.combat
       and EDM.db.profile.combat.iamATank then
        tankGUIDs[playerGUID] = true
    end

    local inRaid = IsInRaid()
    local inParty = IsInGroup() and not inRaid
    local inArena = IsActiveBattlefieldArena and IsActiveBattlefieldArena()
    local inBattleground = UnitInBattleground and UnitInBattleground("player") ~= nil or false

    if inRaid then
        self:ScanRaid()
    elseif inParty then
        self:ScanParty()
    end

    if inArena then
        self:ScanArena()
    end

    Utils.Debug("Group GUIDs updated:", self:GetGroupCount())
end

-- 12.0+ may return tainted SecretValue strings; comparing them with "" throws.
-- Coerces to a plain string or nil.
local function safeStr(val)
    if val == nil then return nil end
    if issecretvalue and issecretvalue(val) then return nil end
    local ok, str = pcall(tostring, val)
    if not ok or str == nil then return nil end
    if issecretvalue and issecretvalue(str) then return nil end
    if str == "" then return nil end
    return str
end

function Parser:ScanRaid()
    for i = 1, 40 do
        local unit = "raid" .. i
        local rawGUID = UnitGUID(unit)
        local guid = safeStr(rawGUID)
        if guid then
            local rawName = UnitName(unit)
            local name = safeStr(rawName)
            if name then
                groupGUIDs[guid] = { name = name, type = "player", owner = nil }
                guidTypeCache[guid] = "player"
                updateTankCache(unit, guid)
                -- compound tokens like "raid1pet" throw on Retail, wrap in pcall
                pcall(function() self:AddPetForUnit(unit .. "pet", guid) end)
            end
        end
    end
end

function Parser:ScanParty()
    for i = 1, 4 do
        local unit = "party" .. i
        local rawGUID = UnitGUID(unit)
        local guid = safeStr(rawGUID)
        if guid then
            local rawName = UnitName(unit)
            local name = safeStr(rawName)
            if name then
                groupGUIDs[guid] = { name = name, type = "player", owner = nil }
                guidTypeCache[guid] = "player"
                updateTankCache(unit, guid)
                pcall(function() self:AddPetForUnit(unit .. "pet", guid) end)
            end
        end
    end
end

function Parser:ScanArena()
    for i = 1, 5 do
        -- arena opponents — GUIDs/names may be SecretValues on 12.0+
        local unit = "arena" .. i
        local rawGUID = UnitGUID(unit)
        local guid = safeStr(rawGUID)
        if guid then
            local rawName = UnitName(unit)
            local name = safeStr(rawName) or ("Arena " .. i)
            groupGUIDs[guid] = { name = name, type = "player", owner = nil }
            guidTypeCache[guid] = "player"
        end

        local petUnit = "arenapet" .. i
        local petOk, rawPetGUID = pcall(UnitGUID, petUnit)
        local petGUID = petOk and safeStr(rawPetGUID) or nil
        if petGUID and guid then
            pcall(function() self:AddPetForUnit(petUnit, guid) end)
        end
    end
end

-- Compound tokens like "raid1pet" throw on 12.0 (pcall); UnitGUID/UnitName
-- may return SecretValues — coerce everything through safeStr.
function Parser:AddPetForUnit(petUnit, ownerGUID)
    local ok, rawPetGUID = pcall(UnitGUID, petUnit)
    if not ok then return end
    local petGUID = safeStr(rawPetGUID)
    if not petGUID then return end

    local nameOk, rawPetName = pcall(UnitName, petUnit)
    local petName = (nameOk and safeStr(rawPetName)) or "Pet"

    groupGUIDs[petGUID] = { name = petName, type = "pet", owner = ownerGUID }
    guidTypeCache[petGUID] = "pet"

    petOwners[petGUID] = ownerGUID
    ownerPets[ownerGUID] = ownerPets[ownerGUID] or {}
    ownerPets[ownerGUID][petGUID] = true
end

function Parser:UpdatePetMapping(unit)
    if not unit then return end

    local rawOwnerGUID = UnitGUID(unit)
    local ownerGUID = safeStr(rawOwnerGUID)
    if not ownerGUID then return end

    -- compound tokens like "arena2pet" throw on 12.0+
    local petUnit = unit .. "pet"
    local ok, rawPetGUID = pcall(UnitGUID, petUnit)
    local petGUID = ok and safeStr(rawPetGUID) or nil

    if petGUID then
        local nameOk, rawPetName = pcall(UnitName, petUnit)
        local petName = (nameOk and safeStr(rawPetName)) or "Pet"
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

-- Only tracks: player, party, raid, plus their pets.
function Parser:IsInGroup(guid)
    if not guid then return false end

    if groupGUIDs[guid] then
        return true
    end

    local guidType = self:GetGUIDType(guid)

    if guidType == "Pet" or guidType == "Creature" then
        local ownerGUID = self:FindPetOwner(guid)
        if ownerGUID and groupGUIDs[ownerGUID] then
            local name = self:GetNameFromGUID(guid)
            groupGUIDs[guid] = { name = name or "Pet", type = "pet", owner = ownerGUID }
            guidTypeCache[guid] = "pet"
            petOwners[guid] = ownerGUID
            return true
        end
    end

    return false
end

function Parser:GetGUIDType(guid)
    if not guid then return nil end

    if guidTypeCache[guid] then
        return guidTypeCache[guid]
    end

    local guidType = strsplit("-", guid)
    guidTypeCache[guid] = guidType
    return guidType
end

function Parser:FindPetOwner(petGUID)
    if petOwners[petGUID] then
        return petOwners[petGUID]
    end

    local ownerGUID = self:ScanTooltipForOwner(petGUID)
    if ownerGUID then
        petOwners[petGUID] = ownerGUID
        return ownerGUID
    end

    return nil
end

-- Placeholder — we currently rely on UNIT_PET / SPELL_SUMMON for pet tracking.
function Parser:ScanTooltipForOwner(petGUID)
    return nil
end

function Parser:GetNameFromGUID(guid)
    if groupGUIDs[guid] then
        return groupGUIDs[guid].name
    end
    return nil
end

-- A GUID's class never changes, and GetClass runs several times per combat
-- event. Utils.GetPlayerInfo builds a fresh table on every call, which at
-- raid event rates is a constant stream of garbage. Only a resolved class is
-- cached, so a not-yet-known GUID is looked up again next time.
local classCache = {}

function Parser:GetClass(guid)
    if not guid then return "UNKNOWN" end

    local cached = classCache[guid]
    if cached then return cached end

    local info = Utils.GetPlayerInfo(guid)
    if info and info.class then
        classCache[guid] = info.class
        return info.class
    end

    -- fall back to owner class for pets
    if guidTypeCache[guid] == "pet" or (groupGUIDs[guid] and groupGUIDs[guid].type == "pet") then
        local ownerGUID = petOwners[guid]
        if ownerGUID then
            local ownerInfo = Utils.GetPlayerInfo(ownerGUID)
            if ownerInfo and ownerInfo.class then
                classCache[guid] = ownerInfo.class
                return ownerInfo.class
            end
        end
    end

    return "UNKNOWN"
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

function Parser:ShouldMergePetDamage()
    return EDM.db and EDM.db.profile and EDM.db.profile.combat and EDM.db.profile.combat.mergePlayerPets
end

-- If pet-merge is enabled and the source is a tracked pet, rewrite to owner
function Parser:GetEffectiveSource(sourceGUID, sourceName, sourceFlags)
    if self:ShouldMergePetDamage() then
        local ownerGUID = petOwners[sourceGUID]
        if ownerGUID and groupGUIDs[ownerGUID] then
            local ownerInfo = groupGUIDs[ownerGUID]
            return ownerGUID, ownerInfo.name, sourceFlags
        end
    end
    return sourceGUID, sourceName, sourceFlags
end

-- Every sub-event OnCombatLogEvent below has a branch for. Keep in step with
-- that if/elseif chain: an event missing here is dropped without a trace.
local TRACKED_SUBEVENTS = {
    SPELL_HEAL_ABSORBED  = true,
    SPELL_AURA_BROKEN    = true,
    SPELL_AURA_BROKEN_SPELL = true,
    SPELL_RESURRECT      = true,
    SPELL_SUMMON         = true,
    SPELL_CAST_SUCCESS   = true,
}
for _, set in ipairs({ C.DAMAGE_EVENTS, C.HEAL_EVENTS, C.MISS_EVENTS, C.DEATH_EVENTS,
                       C.AURA_EVENTS, C.INTERRUPT_EVENTS, C.DISPEL_EVENTS,
                       C.ABSORB_EVENTS, C.ENERGIZE_EVENTS }) do
    for event in pairs(set) do TRACKED_SUBEVENTS[event] = true end
end

function Parser:OnCombatLogEvent()
    -- Two counters, because "no data" has two very different causes and they
    -- are indistinguishable from the outside. If cleuSeen stays 0 the event
    -- never fires at all -- registration was refused. If cleuSeen climbs but
    -- cleuOk stays 0 the event fires and CombatLogGetCurrentEventInfo is gone,
    -- so pcall returns false and every event is dropped one line below without
    -- a word. Forever runs the modern engine, where that function may not
    -- exist, and this is the only way to tell the two apart out of combat.
    EDM.cleuSeen = (EDM.cleuSeen or 0) + 1

    local ok, timestamp, subEvent, hideCaster, sourceGUID, sourceName, sourceFlags, sourceRaidFlags,
          destGUID, destName, destFlags, destRaidFlags = pcall(CombatLogGetCurrentEventInfo)
    if not ok then return end

    EDM.cleuOk = (EDM.cleuOk or 0) + 1

    -- In PvP (arenas/BGs), CLEU fields may be SecretValues.
    -- Coerce GUIDs and names to plain strings; skip event if critical fields are secret.
    sourceGUID = safeStr(sourceGUID)
    sourceName = safeStr(sourceName)
    destGUID = safeStr(destGUID)
    destName = safeStr(destName)

    -- The log carries many events nobody here consumes (casts starting, most
    -- aura traffic on the modern engine, summons of neutral units ...). Drop
    -- them before any group lookup is paid for.
    if not subEvent or not TRACKED_SUBEVENTS[subEvent] then return end

    local segment = DB.Data.currentSegment
    if not segment then return end

    local sourceInGroup = sourceGUID and self:IsInGroup(sourceGUID)
    local destInGroup = destGUID and self:IsInGroup(destGUID)

    if C.DAMAGE_EVENTS[subEvent] then
        -- Reflected damage arrives as a self-hit on the enemy caster
        -- (source == dest, neither in group). If a group member reflected this
        -- spell moments ago, credit the damage to the reflector.
        if sourceGUID and sourceGUID == destGUID and not sourceInGroup then
            local spellId = select(12, CombatLogGetCurrentEventInfo())
            local reflect = self:GetPendingReflect(safeNum(spellId), sourceGUID)
            if reflect then
                self:ProcessDamage(segment, timestamp, subEvent, reflect.guid, reflect.name, reflect.flags,
                                  destGUID, destName, destFlags)
                return
            end
        end
        if sourceGUID or destGUID then
            self:ProcessDamage(segment, timestamp, subEvent, sourceGUID, sourceName, sourceFlags,
                              destGUID, destName, destFlags)
        end

    elseif subEvent == "SPELL_HEAL_ABSORBED" then
        self:ProcessHealAbsorbed(segment, timestamp)

    elseif C.HEAL_EVENTS[subEvent] then
        if sourceGUID then
            if sourceInGroup then
                self:ProcessHealing(segment, timestamp, subEvent, sourceGUID, sourceName, sourceFlags,
                                   destGUID, destName, destFlags)
            else
                -- Healing done by an enemy NPC → "Enemy Healing Done" view
                self:ProcessEnemyHealing(segment, sourceGUID, sourceName, sourceFlags)
            end
        end

    elseif C.MISS_EVENTS[subEvent] then
        if sourceGUID then
            self:ProcessMiss(segment, timestamp, subEvent, sourceGUID, sourceName, sourceFlags,
                            destGUID, destName, destFlags)
        end

    elseif C.DEATH_EVENTS[subEvent] then
        if destGUID then
            if destInGroup then
                self:ProcessDeath(segment, timestamp, subEvent, destGUID, destName, destFlags)
            else
                -- Enemy death → tally it under the dead unit's name.
                self:ProcessFrag(segment, destGUID, destName)
            end
        end

    elseif C.AURA_EVENTS[subEvent] and not EDM.isRetail then
        if sourceInGroup then
            self:ProcessAura(segment, subEvent, sourceGUID, sourceName, sourceFlags,
                             destGUID, destName, destFlags)
        elseif destInGroup then
            -- Hostile debuff landing on the group → "Auras & Void Zones"
            self:ProcessBadDebuff(segment, subEvent)
        end

    elseif C.INTERRUPT_EVENTS[subEvent] then
        if sourceGUID then
            self:ProcessInterrupt(segment, timestamp, sourceGUID, sourceName, sourceFlags)
        end

    elseif C.DISPEL_EVENTS[subEvent] then
        if sourceGUID then
            self:ProcessDispel(segment, timestamp, sourceGUID, sourceName, sourceFlags)
        end

    elseif C.ABSORB_EVENTS[subEvent] then
        if sourceGUID or destGUID then
            self:ProcessAbsorb(segment, timestamp, subEvent, sourceGUID, sourceName, sourceFlags,
                              destGUID, destName, destFlags)
        end

    elseif subEvent == "SPELL_AURA_BROKEN" or subEvent == "SPELL_AURA_BROKEN_SPELL" then
        -- A crowd-control aura was removed by damage — credit the breaker.
        if sourceGUID then
            self:ProcessCCBreak(segment, sourceGUID, sourceName, sourceFlags)
        end

    elseif subEvent == "SPELL_RESURRECT" then
        if sourceGUID then
            self:ProcessResurrect(segment, sourceGUID, sourceName, sourceFlags)
        end

    elseif subEvent == "SPELL_SUMMON" then
        if sourceGUID and destGUID then
            self:ProcessSummon(sourceGUID, sourceName, destGUID, destName)
        end

    elseif C.ENERGIZE_EVENTS[subEvent] then
        if sourceInGroup then
            self:ProcessEnergize(segment, sourceGUID, sourceName, sourceFlags)
        end

    elseif subEvent == "SPELL_CAST_SUCCESS" and sourceInGroup then
        self:ProcessPotion(segment, sourceGUID, sourceName, sourceFlags)
        self:ProcessCast(segment, sourceGUID, sourceName, sourceFlags)
    end
end

-- Real regen power types (mirrors the reference meter's energy_types exactly).
-- Focus is intentionally NOT here — the reference doesn't track it either.
local ENERGIZE_POWER = {
    [0] = true,  -- Mana
    [1] = true,  -- Rage
    [3] = true,  -- Energy
    [6] = true,  -- Runic Power
}

-- Class resources counted under "Other Resources" (reference resource_types).
local RESOURCE_POWER = {
    [4]  = true,  -- Combo Points
    [5]  = true,  -- Runes
    [7]  = true,  -- Soul Shards
    [8]  = true,  -- Lunar Power
    [9]  = true,  -- Holy Power
    [11] = true,  -- Maelstrom
    [12] = true,  -- Chi
    [13] = true,  -- Insanity
    [16] = true,  -- Arcane Charges
    [17] = true,  -- Fury
    [18] = true,  -- Pain
}

-- Enum.PowerType.Alternate (encounter-specific alternate power bars)
local ALTERNATE_POWER_TYPE = 10

function Parser:ProcessEnergize(segment, sourceGUID, sourceName, sourceFlags)
    -- Resource modes are Classic-family only; Retail 12.0 CLEU is restricted.
    if EDM.isRetail then return end

    -- SPELL_ENERGIZE payload: spellId(12), spellName(13), spellSchool(14),
    -- amount(15), overEnergize(16), powerType(17).
    local rawSpellId, rawSpellName, _, rawAmount, _, rawPowerType = select(12, CombatLogGetCurrentEventInfo())
    local spellId = safeNum(rawSpellId)
    local amount = safeNum(rawAmount)
    local powerType = safeNum(rawPowerType)
    if not spellId or not amount or amount <= 0 then return end
    if not powerType then return end

    local effSrcGUID, effSrcName, effSrcFlags = self:GetEffectiveSource(sourceGUID, sourceName, sourceFlags)
    local sourceClass = self:GetClass(effSrcGUID)

    if ENERGIZE_POWER[powerType] then
        local spellInfo = Utils.GetSpellInfo(spellId)
        local spellIcon = spellInfo and spellInfo.icon
        DB:RecordResource(segment, effSrcGUID, effSrcName, sourceClass, effSrcFlags,
                          spellId, rawSpellName or (spellInfo and spellInfo.name), spellIcon, amount, powerType)
    elseif powerType == ALTERNATE_POWER_TYPE then
        -- Alternate power (encounter mechanic)
        DB:RecordSimple(segment, effSrcGUID, effSrcName, sourceClass, effSrcFlags, "alternatePowerGain", amount)
    elseif RESOURCE_POWER[powerType] then
        -- Class resource (combo points, chi, holy power, runes…)
        DB:RecordSimple(segment, effSrcGUID, effSrcName, sourceClass, effSrcFlags, "otherResourceGain", amount)
    end
    -- Anything else (e.g. Focus) is ignored, matching the reference meter.
end

-- Minimal curated list of combat potion spell IDs covering modern expansions.
-- Shared by the reference's potion-tracking plugin logic; feel free to expand.
local POTION_SPELLS = {
    [431416] = true, [431473] = true, [431932] = true, [431930] = true, -- TWW combat potions
    [441410] = true, [441416] = true,                                   -- TWW augment runes
    [371036] = true, [371028] = true, [371172] = true,                  -- DF potions
    [307192] = true, [307193] = true, [307194] = true,                  -- SL potions
    [269853] = true, [279152] = true, [298152] = true,                  -- BFA potions
    [188028] = true, [188027] = true, [156426] = true,                  -- Legion/WoD
    [105697] = true, [105706] = true, [105704] = true, [105701] = true, -- MoP
    [79469]  = true, [79481]  = true,                                   -- Cata
    [53908]  = true, [53909]  = true, [53762]  = true, [43569]  = true, -- Wrath
    [33447]  = true, [28494]  = true, [28495]  = true,                  -- TBC
    [17534]  = true, [6615]   = true, [11359]  = true,                  -- Vanilla flasks/potions
}

function Parser:ProcessPotion(segment, sourceGUID, sourceName, sourceFlags)
    local rawSpellId = select(12, CombatLogGetCurrentEventInfo())
    local spellId = safeNum(rawSpellId)
    if not spellId or not POTION_SPELLS[spellId] then return end

    local effSrcGUID, effSrcName, effSrcFlags = self:GetEffectiveSource(sourceGUID, sourceName, sourceFlags)
    local actor = DB:GetActor(segment, effSrcGUID, effSrcName, self:GetClass(effSrcGUID), effSrcFlags)
    if not actor then return end
    actor.potionsUsed = (actor.potionsUsed or 0) + 1
    actor.potionList = actor.potionList or {}
    actor.potionList[spellId] = (actor.potionList[spellId] or 0) + 1
end

-- Curated defensive cooldowns across Classic / TBC / MoP. Stable spell IDs
-- for the major personal survival cooldowns; expand freely.
local DEFENSIVE_CD_SPELLS = {
    -- Warrior
    [871]=true,[12975]=true,[23920]=true,[114030]=true,[118038]=true,[97462]=true,
    -- Paladin
    [642]=true,[498]=true,[633]=true,[31850]=true,[86659]=true,[31821]=true,[6940]=true,[1022]=true,
    -- Hunter
    [19263]=true,[5384]=true,[109304]=true,[186265]=true,
    -- Rogue
    [5277]=true,[31224]=true,[1856]=true,[45182]=true,[114018]=true,
    -- Priest
    [47585]=true,[33206]=true,[47788]=true,[19236]=true,[62618]=true,[81782]=true,
    -- Death Knight
    [48792]=true,[48707]=true,[55233]=true,[49028]=true,[51052]=true,[49039]=true,
    -- Shaman
    [108271]=true,[30823]=true,[98008]=true,[16188]=true,
    -- Mage
    [45438]=true,[11426]=true,[1463]=true,[113862]=true,[110960]=true,
    -- Warlock
    [104773]=true,[110913]=true,[108416]=true,[6229]=true,
    -- Monk (MoP)
    [115203]=true,[115295]=true,[115176]=true,[122278]=true,[122783]=true,[116849]=true,
    -- Druid
    [22812]=true,[61336]=true,[22842]=true,[102342]=true,[102558]=true,
}

function Parser:ProcessCast(segment, sourceGUID, sourceName, sourceFlags)
    local rawSpellId, rawSpellName, _, rawSpellIcon = select(12, CombatLogGetCurrentEventInfo())
    local spellId = safeNum(rawSpellId)
    if not spellId then return end

    local effSrcGUID, effSrcName, effSrcFlags = self:GetEffectiveSource(sourceGUID, sourceName, sourceFlags)
    local actor = DB:GetActor(segment, effSrcGUID, effSrcName, self:GetClass(effSrcGUID), effSrcFlags)
    if not actor then return end

    -- Defensive cooldown usage
    if DEFENSIVE_CD_SPELLS[spellId] then
        local spellInfo = Utils.GetSpellInfo(spellId)
        local icon = rawSpellIcon or (spellInfo and spellInfo.icon)
        local name = rawSpellName or (spellInfo and spellInfo.name) or ("Spell " .. spellId)
        local function bumpCD(seg, act)
            if not act then return end
            act.defensiveCooldowns = (act.defensiveCooldowns or 0) + 1
            act.defensiveCdSpells = act.defensiveCdSpells or {}
            local e = act.defensiveCdSpells[spellId]
            if not e then e = { name = name, icon = icon, count = 0 }; act.defensiveCdSpells[spellId] = e end
            e.count = e.count + 1
        end
        bumpCD(segment, actor)
        if DB.Data.overallSegment and DB.Data.overallSegment ~= segment then
            bumpCD(DB.Data.overallSegment,
                DB:GetActor(DB.Data.overallSegment, effSrcGUID, effSrcName, self:GetClass(effSrcGUID), effSrcFlags))
        end
    end

    actor.casts = (actor.casts or 0) + 1
    actor.castSpells = actor.castSpells or {}
    local entry = actor.castSpells[spellId]
    if not entry then
        entry = { name = rawSpellName or "?", icon = rawSpellIcon, count = 0 }
        actor.castSpells[spellId] = entry
    end
    entry.count = entry.count + 1

    -- Also update overall segment
    if DB.Data.overallSegment and DB.Data.overallSegment ~= segment then
        local ovActor = DB:GetActor(DB.Data.overallSegment, effSrcGUID, effSrcName, self:GetClass(effSrcGUID), effSrcFlags)
        if ovActor then
            ovActor.casts = (ovActor.casts or 0) + 1
            ovActor.castSpells = ovActor.castSpells or {}
            local ovEntry = ovActor.castSpells[spellId]
            if not ovEntry then
                ovEntry = { name = rawSpellName or "?", icon = rawSpellIcon, count = 0 }
                ovActor.castSpells[spellId] = ovEntry
            end
            ovEntry.count = ovEntry.count + 1
        end
    end
end

function Parser:ProcessSummon(ownerGUID, ownerName, petGUID, petName)
    if not ownerGUID or not petGUID then return end
    if not self:IsInGroup(ownerGUID) then return end

    groupGUIDs[petGUID] = { name = petName or "Pet", type = "pet", owner = ownerGUID }
    guidTypeCache[petGUID] = "pet"
    petOwners[petGUID] = ownerGUID
    ownerPets[ownerGUID] = ownerPets[ownerGUID] or {}
    ownerPets[ownerGUID][petGUID] = true

    Utils.Debug("Pet summoned:", petName, "by", ownerName)
end

-- Damage-taken tally for one actor. A plain function, not a closure inside
-- ProcessDamage: that runs on every hit against a group member, and a closure
-- there is one more allocation per event.
local function tallyDamageTaken(actor, dtAmount, avoidable, srcKey, srcName,
                                spellId, spellName, spellIcon)
    actor.damageTaken = actor.damageTaken + dtAmount

    -- Avoidable damage taken: environmental hits + any hit whose source is not
    -- in the player's group (mobs, NPC abilities, traps, swirlies, etc).
    -- Players standing in fire get attributed to this counter without a
    -- curated spell list.
    if avoidable then
        actor.avoidableDamageTaken = (actor.avoidableDamageTaken or 0) + dtAmount
    end

    local src = actor.sources[srcKey]
    if not src then
        src = DB.CreateTargetData(srcKey, srcName)
        actor.sources[srcKey] = src
    end
    src.damage = src.damage + dtAmount

    -- Per-spell damage taken. Melee swings are included on purpose: the
    -- reference stores melee as a pseudo-spell, so its by-spell view has a
    -- "Melee" row and the aggregated totals match.
    local spells = actor.damageTakenSpells
    if not spells then spells = {}; actor.damageTakenSpells = spells end
    local dts = spells[spellId]
    if not dts then
        dts = { name = spellName, icon = spellIcon, damage = 0, hits = 0 }
        spells[spellId] = dts
    end
    dts.damage = dts.damage + dtAmount
    dts.hits = dts.hits + 1
end

function Parser:ProcessDamage(segment, timestamp, subEvent, sourceGUID, sourceName, sourceFlags,
                              destGUID, destName, destFlags)
    local sourceInGroup = sourceGUID and self:IsInGroup(sourceGUID)
    local destInGroup = destGUID and self:IsInGroup(destGUID)

    if not sourceInGroup and not destInGroup then return end

    local spellId, spellName, spellSchool
    local rawAmount, overkill, school, resisted, blocked, absorbed, critical, glancing, crushing

    if subEvent == "SWING_DAMAGE" then
        rawAmount, overkill, school, resisted, blocked, absorbed, critical, glancing, crushing =
            select(12, CombatLogGetCurrentEventInfo())
        spellId = 6603
        spellName = "Melee"
        spellSchool = 1
    elseif subEvent == "ENVIRONMENTAL_DAMAGE" then
        local envType
        envType, rawAmount, overkill, school, resisted, blocked, absorbed, critical, glancing, crushing =
            select(12, CombatLogGetCurrentEventInfo())
        spellId = 0
        spellName = safeStr(envType) or "Environment"
        spellSchool = school or 1
    else
        spellId, spellName, spellSchool, rawAmount, overkill, school, resisted, blocked, absorbed, critical, glancing, crushing =
            select(12, CombatLogGetCurrentEventInfo())
    end

    -- In PvP, amounts may be SecretValues — skip if we can't read them.
    -- Count the portion absorbed by the target's shields as damage done: the
    -- combat log's `amount` is the post-absorb health loss, so the attacker's
    -- real output is amount + absorbed. Without this, damage is undercounted
    -- whenever a target has an absorb shield (and fully-absorbed hits, where
    -- amount is 0, would be dropped entirely).
    local amount = safeNum(rawAmount) or 0
    local absorbedAmt = safeNum(absorbed) or 0
    amount = amount + absorbedAmt
    if amount == 0 then return end
    overkill = safeNum(overkill) or 0

    -- Overkill is cut from the killing hit ONLY while inside an instance
    -- (open-world numbers keep the full hit), and the reference adds one to
    -- the reported overkill before subtracting — keep that quirk so the
    -- totals match to the point.
    if isInInstance and overkill > 0 then
        amount = amount - (overkill + 1)
        if amount < 0 then amount = 0 end
    end
    spellName = safeStr(spellName) or ("Spell " .. (spellId or 0))

    local spellInfo = Utils.GetSpellInfo(spellId)
    local spellIcon = spellInfo and spellInfo.icon

    if sourceInGroup then
        local effSourceGUID, effSourceName, effSourceFlags = self:GetEffectiveSource(sourceGUID, sourceName, sourceFlags)
        local sourceClass = self:GetClass(effSourceGUID)

        -- Periodic (DoT) ticks can't crit; flag them so crit-rate stats stay
        -- accurate for hybrid spells like Fireball (direct hit + small DoT).
        local isPeriodic = (subEvent == "SPELL_PERIODIC_DAMAGE")

        DB:RecordDamage(segment, effSourceGUID, effSourceName, sourceClass, effSourceFlags,
                        destGUID, destName, destFlags,
                        spellId, spellName, spellIcon, amount, overkill, spellSchool, critical, isPeriodic)

        -- inline to avoid a separate CLEU frame, which would trip ADDON_ACTION_FORBIDDEN
        if critical and EDM.UI then
            EDM.UI:FlashBar(effSourceGUID)
        end
    end

    if destInGroup then
        local destClass = self:GetClass(destGUID)
        local destActor = DB:GetActor(segment, destGUID, destName, destClass, destFlags)
        if destActor then
            -- Tank monks: the absorbed portion is Stagger — it hits again
            -- later as the Stagger dot, so counting it now would double the
            -- damage taken. The reference subtracts it at hit time.
            local dtAmount = amount
            if absorbedAmt > 0 and destClass == "MONK" and tankGUIDs[destGUID] then
                dtAmount = amount - absorbedAmt
                if dtAmount < 0 then dtAmount = 0 end
            end

            local srcKey = sourceGUID or "Environment"
            local srcName = sourceName or "Environment"
            local avoidable = (subEvent == "ENVIRONMENTAL_DAMAGE" or not sourceInGroup)

            -- Every damage-taken tally lands on the segment AND on Overall.
            -- Without the Overall copy the Damage Taken / Avoidable views of
            -- the Overall segment stayed empty for players.
            tallyDamageTaken(destActor, dtAmount, avoidable, srcKey, srcName,
                             spellId, spellName, spellIcon)
            local overall = DB.Data.overallSegment
            if overall and overall ~= segment then
                local ovActor = DB:GetActor(overall, destGUID, destName, destClass, destFlags)
                if ovActor then
                    tallyDamageTaken(ovActor, dtAmount, avoidable, srcKey, srcName,
                                     spellId, spellName, spellIcon)
                end
            end

            -- Tank avoidance: how each incoming attack resolved. Tanks only,
            -- matching the reference.
            if tankGUIDs[destGUID] then
                DB:RecordAvoidanceHit(segment, destGUID, destName, destClass, destFlags,
                    sourceName or "Environment", subEvent == "SWING_DAMAGE",
                    safeNum(blocked) or 0, absorbedAmt, dtAmount)
            end

            -- Damage from a hostile spell that is also tracked as a boss debuff
            -- feeds that debuff's "Auras & Void Zones" entry.
            if not sourceInGroup then
                DB:AddBossDebuffDamage(segment, spellId, amount)
            end

            -- Feed the death-recap timeline buffer.
            DB:PushRecentEvent(destActor, timestamp, spellName, spellIcon, dtAmount, srcName, false)
        end
    end

    -- Friendly fire: a group member dealing damage to another friendly group
    -- member (not self). Credits the source's friendlyFire total.
    if sourceInGroup and destInGroup and sourceGUID and destGUID and sourceGUID ~= destGUID then
        local ffGUID, ffName, ffFlags = self:GetEffectiveSource(sourceGUID, sourceName, sourceFlags)
        local ffActor = DB:GetActor(segment, ffGUID, ffName, self:GetClass(ffGUID), ffFlags)
        if ffActor then
            ffActor.friendlyFire = (ffActor.friendlyFire or 0) + amount
            if DB.Data.overallSegment and DB.Data.overallSegment ~= segment then
                local ov = DB:GetActor(DB.Data.overallSegment, ffGUID, ffName, self:GetClass(ffGUID), ffFlags)
                if ov then ov.friendlyFire = (ov.friendlyFire or 0) + amount end
            end
        end
    end

    -- enemy NPC hit by a group member — bookkeeping for "damage to enemy" views
    if sourceInGroup and not destInGroup and destGUID then
        local guidType = self:GetGUIDType(destGUID)
        if guidType == "Creature" or guidType == "Vehicle" then
            local eSrcGUID, eSrcName = self:GetEffectiveSource(sourceGUID, sourceName, sourceFlags)

            local enemyActor = DB:GetActor(segment, destGUID, destName, "ENEMY", destFlags)
            if enemyActor then
                enemyActor.isEnemy = true
                enemyActor.damageTaken = enemyActor.damageTaken + amount

                if not enemyActor.sources[eSrcGUID] then
                    enemyActor.sources[eSrcGUID] = DB.CreateTargetData(eSrcGUID, eSrcName)
                end
                enemyActor.sources[eSrcGUID].damage = enemyActor.sources[eSrcGUID].damage + amount
                enemyActor.sources[eSrcGUID].hits = enemyActor.sources[eSrcGUID].hits + 1
            end

            if DB.Data.overallSegment then
                local overallEnemy = DB:GetActor(DB.Data.overallSegment, destGUID, destName, "ENEMY", destFlags)
                if overallEnemy then
                    overallEnemy.isEnemy = true
                    overallEnemy.damageTaken = overallEnemy.damageTaken + amount
                    if not overallEnemy.sources[eSrcGUID] then
                        overallEnemy.sources[eSrcGUID] = DB.CreateTargetData(eSrcGUID, eSrcName)
                    end
                    overallEnemy.sources[eSrcGUID].damage = overallEnemy.sources[eSrcGUID].damage + amount
                    overallEnemy.sources[eSrcGUID].hits = overallEnemy.sources[eSrcGUID].hits + 1
                end
            end
        end
    end
end

function Parser:ProcessHealing(segment, timestamp, subEvent, sourceGUID, sourceName, sourceFlags,
                               destGUID, destName, destFlags)
    if not self:IsInGroup(sourceGUID) then return end

    local effSourceGUID, effSourceName, effSourceFlags = self:GetEffectiveSource(sourceGUID, sourceName, sourceFlags)

    local spellId, rawSpellName, spellSchool, rawAmount, rawOverhealing, absorbed, critical =
        select(12, CombatLogGetCurrentEventInfo())

    local amount = safeNum(rawAmount)
    if not amount or amount == 0 then return end
    local overhealing = safeNum(rawOverhealing) or 0
    local spellName = safeStr(rawSpellName) or ("Spell " .. (spellId or 0))

    local spellInfo = Utils.GetSpellInfo(spellId)
    local spellIcon = spellInfo and spellInfo.icon
    local sourceClass = self:GetClass(effSourceGUID)

    DB:RecordHealing(segment, effSourceGUID, effSourceName, sourceClass, effSourceFlags,
                     destGUID, destName, destFlags,
                     spellId, spellName, spellIcon, amount, overhealing, critical)

    -- Death-recap timeline: record the EFFECTIVE heal received on the target.
    if destGUID and self:IsInGroup(destGUID) then
        local effHeal = amount - (overhealing or 0)
        if effHeal > 0 then
            local destActor = DB:GetActor(segment, destGUID, destName, self:GetClass(destGUID), destFlags)
            if destActor then
                DB:PushRecentEvent(destActor, timestamp, spellName, spellIcon, effHeal, effSourceName, true)
            end
        end
    end
end

-- Pending spell reflects: key = spellId .. "-" .. casterGUID. When a group
-- member reflects an enemy spell, the reflected damage later arrives as a
-- self-hit (source == dest == the enemy caster); this cache lets us credit
-- that damage to the reflector instead.
local reflectCache = {}

function Parser:GetPendingReflect(spellId, casterGUID)
    if not spellId or not casterGUID then return nil end
    local key = tostring(spellId) .. "-" .. casterGUID
    local entry = reflectCache[key]
    if entry then
        if (GetTime() - entry.t) <= 5 then
            reflectCache[key] = nil
            return entry
        end
        reflectCache[key] = nil
    end
    return nil
end

function Parser:ProcessMiss(segment, timestamp, subEvent, sourceGUID, sourceName, sourceFlags,
                            destGUID, destName, destFlags)
    local effSourceGUID, effSourceName, effSourceFlags = self:GetEffectiveSource(sourceGUID, sourceName, sourceFlags)

    local spellId, rawSpellName, spellSchool, missType, isOffHand, amountMissed, critical

    if subEvent == "SWING_MISSED" then
        missType, isOffHand, amountMissed, critical = select(12, CombatLogGetCurrentEventInfo())
        spellId = 6603
        rawSpellName = "Melee"
    else
        spellId, rawSpellName, spellSchool, missType, isOffHand, amountMissed, critical =
            select(12, CombatLogGetCurrentEventInfo())
    end

    local spellName = safeStr(rawSpellName) or ("Spell " .. (spellId or 0))
    missType = safeStr(missType)
    if not missType then return end

    -- A group member reflected an enemy's spell: remember it so the incoming
    -- self-hit on the caster can be credited to the reflector.
    if missType == "REFLECT" and spellId and sourceGUID and destGUID
       and self:IsInGroup(destGUID) then
        reflectCache[tostring(spellId) .. "-" .. sourceGUID] = {
            guid = destGUID, name = destName, flags = destFlags, t = GetTime(),
        }
    end

    -- Tank avoidance: an attack that never landed. Recorded before the
    -- source-side filter below, because the attacker here is the ENEMY.
    if destGUID and tankGUIDs[destGUID] then
        DB:RecordAvoidanceMiss(segment, destGUID, destName, self:GetClass(destGUID), destFlags,
            sourceName or "Environment", missType, safeNum(amountMissed) or 0)
    end

    if not self:IsInGroup(sourceGUID) then return end

    local sourceClass = self:GetClass(effSourceGUID)

    local actor = DB:GetActor(segment, effSourceGUID, effSourceName, sourceClass, effSourceFlags)
    if not actor then return end

    local ability = DB:GetAbility(actor, spellId, spellName)
    if ability then
        ability.misses[missType] = (ability.misses[missType] or 0) + 1
    end
end

function Parser:ProcessDeath(segment, timestamp, subEvent, destGUID, destName, destFlags)
    if not self:IsInGroup(destGUID) then return end

    -- TODO: track last hit for killing-blow info; for now just record the death itself
    local lastSource = nil
    local lastSpell = nil
    local lastDamage = 0

    DB:RecordDeath(segment, timestamp, destGUID, destName, lastSource, nil, lastSpell, lastDamage, 0)

    Utils.Debug("Death recorded for:", destName)
end

-- Healing done by an enemy NPC — tracked on an enemy actor so the
-- "Enemy Healing Done" view can rank enemy healers.
function Parser:ProcessEnemyHealing(segment, sourceGUID, sourceName, sourceFlags)
    local guidType = self:GetGUIDType(sourceGUID)
    if guidType ~= "Creature" and guidType ~= "Vehicle" and guidType ~= "Pet" then return end

    local rawAmount, rawOver = select(15, CombatLogGetCurrentEventInfo())
    local amount = safeNum(rawAmount)
    if not amount or amount <= 0 then return end
    local over = safeNum(rawOver) or 0
    local effective = amount - over
    if effective <= 0 then return end

    local function bump(seg)
        local a = DB:GetActor(seg, sourceGUID, sourceName, "ENEMY", sourceFlags)
        if a then
            a.isEnemy = true
            a.enemyHealingDone = (a.enemyHealingDone or 0) + effective
        end
    end
    bump(segment)
    if DB.Data.overallSegment and DB.Data.overallSegment ~= segment then
        bump(DB.Data.overallSegment)
    end
end

-- Tally an enemy death. Mirrors the reference meter: one row per DEAD UNIT'S
-- NAME with a kill count, not an attribution to the player who finished it.
function Parser:ProcessFrag(segment, destGUID, destName)
    if not destName then return end
    local guidType = self:GetGUIDType(destGUID)
    if guidType ~= "Creature" and guidType ~= "Vehicle"
       and guidType ~= "Pet" and guidType ~= "Player" then
        return
    end
    DB:RecordFrag(segment, destName)
end

-- Aura uptime: track how long buffs/debuffs cast by a group member stay active.
-- auraType (position 15) tells buff from debuff; friendly/enemy target follows.
-- Buffs cast by one player that are ALSO credited to the player receiving
-- them (the reference's CreditBuffToTarget list, shown as "Spell [Caster]"
-- rows in the receiver's buff list). Only Power Infusion can actually occur
-- on Classic-family clients; the Retail-era ids are inert here but the list
-- is kept identical to the reference on purpose.
local BUFFS_ON_TARGET = {
    [395152] = true, -- Ebon Might
    [410089] = true, -- Prescience
    [10060]  = true, -- Power Infusion
    [194384] = true, -- Atonement
    [378134] = true, -- Rallied to Victory
    [436159] = true, -- Boon of Binding
}

-- Buffs whose uptime is credited to the RECEIVER instead of the caster
-- (reference: buffs_to_other_players). All Retail-era ids — inert on the
-- Classic-family clients, kept identical to the reference on purpose.
local BUFFS_TO_OTHER_PLAYERS = {
    [413426] = true, -- Rippling Anthem
    [405734] = true, -- Spore Tender
    [406785] = true, -- Invigorating Spore Cloud
}

-- Self-cast auras with no duration/expiration seen at the combat-start scan
-- (world buffs, weekly buffs). The reference ignores these entirely.
local ignoredWorldAuras = {}

-- Self-buffs with exactly 1h duration; entries with 100% uptime are culled
-- from the buff list at segment end (reference: OneHourAuras).
EDM.OneHourAuras = EDM.OneHourAuras or {}

function Parser:ProcessAura(segment, subEvent, sourceGUID, sourceName, sourceFlags,
                            destGUID, destName, destFlags)
    local rawSpellId, rawSpellName, _, auraType = select(12, CombatLogGetCurrentEventInfo())
    local spellId = safeNum(rawSpellId)
    if not spellId then return end
    if ignoredWorldAuras[spellId] then return end

    -- DOSE events are stack changes only — they neither open nor close an
    -- interval. REFRESH does close and reopen one, so it is handled below.
    if subEvent == "SPELL_AURA_APPLIED_DOSE" or subEvent == "SPELL_AURA_REMOVED_DOSE" then
        return
    end

    local isDebuff = (safeStr(auraType) == "DEBUFF")
    local eGUID, eName, eFlags = self:GetEffectiveSource(sourceGUID, sourceName, sourceFlags)
    local now = GetTime()
    local spellInfo = Utils.GetSpellInfo(spellId)
    local spellIcon = spellInfo and spellInfo.icon
    local spellName = safeStr(rawSpellName) or (spellInfo and spellInfo.name) or ("Spell " .. spellId)

    -- Who owns the uptime clock. Debuffs: always the caster. Buffs follow
    -- the reference's attribution rules exactly: self-buffs (a pet buffing
    -- its owner resolves to self via GetEffectiveSource), the
    -- credit-to-target list (caster clock + receiver entry), and the short
    -- list credited to the receiver instead. Any OTHER buff cast on another
    -- unit is not tracked at all — tracking everything was an invention.
    local cGUID, cName, cFlags = eGUID, eName, eFlags
    if not isDebuff then
        if BUFFS_ON_TARGET[spellId] then
            -- caster keeps the main clock; receiver entry added below
        elseif eGUID == destGUID then
            -- self-buff
        elseif BUFFS_TO_OTHER_PLAYERS[spellId] and destGUID and self:IsInGroup(destGUID) then
            cGUID, cName, cFlags = destGUID, destName, destFlags
        else
            return
        end
    end

    if subEvent == "SPELL_AURA_APPLIED" then
        DB:RecordAuraApply(segment, cGUID, cName, self:GetClass(cGUID), cFlags,
                           destGUID, spellId, spellName, spellIcon, isDebuff, now)
    elseif subEvent == "SPELL_AURA_REFRESH" then
        DB:RecordAuraRefresh(segment, cGUID, cName, self:GetClass(cGUID), cFlags,
                             destGUID, spellId, isDebuff, now)
    elseif subEvent == "SPELL_AURA_REMOVED" then
        DB:RecordAuraRemove(segment, cGUID, cName, self:GetClass(cGUID), cFlags,
                            destGUID, spellId, isDebuff, now)
    end

    -- Credit-to-target buffs additionally run a clock on the RECEIVER
    -- (all three phases forward, exactly like the reference).
    if not isDebuff and BUFFS_ON_TARGET[spellId]
       and destGUID and destGUID ~= eGUID and self:IsInGroup(destGUID) then
        local phase = (subEvent == "SPELL_AURA_APPLIED" and "apply")
            or (subEvent == "SPELL_AURA_REFRESH" and "refresh")
            or "remove"
        DB:RecordReceivedBuff(segment, destGUID, destName, self:GetClass(destGUID), destFlags,
                              eName, spellId, spellName, spellIcon, phase, now)
    end
end

-- Combat-start snapshot: buffs already active when the fight begins would
-- otherwise never fire SPELL_AURA_APPLIED, leaving pre-pull buffs at 0%
-- uptime. Like the reference, scan every group member's HELPFUL auras and
-- open the clock for SELF-cast ones. The matching close comes from
-- FinalizeAuraUptime at segment end. The scan also learns which auras are
-- world buffs (ignored) and which are one-hour buffs (culled later at 100%).
function Parser:ScanGroupBuffs(segment)
    if EDM.isRetail or not segment then return end

    local now = GetTime()

    local function scanUnit(unit)
        local guid = safeStr(UnitGUID(unit))
        local name = safeStr(UnitName(unit))
        if not guid or not name then return end
        for buffIndex = 1, 41 do
            local auraName, auraIcon, duration, expirationTime, casterUnit, auraSpellId
            if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
                local info = C_UnitAuras.GetAuraDataByIndex(unit, buffIndex, "HELPFUL")
                if not info then break end
                auraName, auraIcon = info.name, info.icon
                duration, expirationTime = info.duration, info.expirationTime
                casterUnit, auraSpellId = info.sourceUnit, info.spellId
            else
                local n, icon, _, _, dur, expTime, caster, _, _, sid = UnitAura(unit, buffIndex, "HELPFUL")
                if not n then break end
                auraName, auraIcon = n, icon
                duration, expirationTime = dur, expTime
                casterUnit, auraSpellId = caster, sid
            end

            if auraSpellId and casterUnit and UnitExists(casterUnit) and UnitIsUnit(casterUnit, unit) then
                if (duration or 0) == 0 and (expirationTime or 0) == 0 then
                    -- permanent world/weekly aura — never track it
                    ignoredWorldAuras[auraSpellId] = true
                elseif duration == 3600 then
                    EDM.OneHourAuras[auraSpellId] = true
                end
                if not ignoredWorldAuras[auraSpellId] then
                    DB:RecordAuraApply(segment, guid, name, self:GetClass(guid), nil,
                                       guid, auraSpellId, auraName, auraIcon, false, now)
                end
            end
        end
    end

    scanUnit("player")
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            pcall(scanUnit, "raid" .. i)
        end
    elseif IsInGroup() then
        for i = 1, GetNumGroupMembers() - 1 do
            pcall(scanUnit, "party" .. i)
        end
    end
end

-- A debuff cast by something outside the group onto a group member. Tracked as
-- its own "Auras & Void Zones" entry (uptime here, damage added in ProcessDamage).
function Parser:ProcessBadDebuff(segment, subEvent)
    local rawSpellId, rawSpellName, _, auraType = select(12, CombatLogGetCurrentEventInfo())
    local spellId = safeNum(rawSpellId)
    if not spellId then return end
    if safeStr(auraType) ~= "DEBUFF" then return end

    -- DOSE events only change stacks; they open and close no interval.
    if subEvent == "SPELL_AURA_APPLIED_DOSE" or subEvent == "SPELL_AURA_REMOVED_DOSE" then
        return
    end

    local phase
    if subEvent == "SPELL_AURA_APPLIED" then phase = "apply"
    elseif subEvent == "SPELL_AURA_REFRESH" then phase = "refresh"
    elseif subEvent == "SPELL_AURA_REMOVED" then phase = "remove"
    else return end

    local spellInfo = Utils.GetSpellInfo(spellId)
    local spellName = safeStr(rawSpellName) or (spellInfo and spellInfo.name) or ("Spell " .. spellId)
    DB:RecordBossDebuffAura(segment, spellId, spellName, spellInfo and spellInfo.icon,
                            phase, GetTime())
end

function Parser:ProcessInterrupt(segment, timestamp, sourceGUID, sourceName, sourceFlags)
    if not self:IsInGroup(sourceGUID) then return end

    local effSourceGUID, effSourceName, effSourceFlags = self:GetEffectiveSource(sourceGUID, sourceName, sourceFlags)

    local spellId, rawSpellName, spellSchool, extraSpellId, rawExtraSpellName =
        select(12, CombatLogGetCurrentEventInfo())

    local spellName = safeStr(rawSpellName) or ("Spell " .. (spellId or 0))
    local extraSpellName = safeStr(rawExtraSpellName) or ("Spell " .. (extraSpellId or 0))
    local sourceClass = self:GetClass(effSourceGUID)

    DB:RecordInterrupt(segment, effSourceGUID, effSourceName, sourceClass, effSourceFlags, spellId, spellName, extraSpellId, extraSpellName)

    Utils.Debug("Interrupt recorded for:", effSourceName, "->", extraSpellName)
end

function Parser:ProcessDispel(segment, timestamp, sourceGUID, sourceName, sourceFlags)
    if not self:IsInGroup(sourceGUID) then return end

    local effSourceGUID, effSourceName, effSourceFlags = self:GetEffectiveSource(sourceGUID, sourceName, sourceFlags)

    local spellId, rawSpellName, spellSchool, extraSpellId, rawExtraSpellName =
        select(12, CombatLogGetCurrentEventInfo())

    local spellName = safeStr(rawSpellName) or ("Spell " .. (spellId or 0))
    local extraSpellName = safeStr(rawExtraSpellName) or ("Spell " .. (extraSpellId or 0))
    local sourceClass = self:GetClass(effSourceGUID)

    DB:RecordDispel(segment, effSourceGUID, effSourceName, sourceClass, effSourceFlags, spellId, spellName, extraSpellId, extraSpellName)

    Utils.Debug("Dispel recorded for:", effSourceName, "->", extraSpellName)
end

-- A crowd-control aura was broken by this source's damage (e.g. an early
-- Polymorph/Sap/Freezing Trap break). Credit the breaker.
function Parser:ProcessCCBreak(segment, sourceGUID, sourceName, sourceFlags)
    if not self:IsInGroup(sourceGUID) then return end
    local eGUID, eName, eFlags = self:GetEffectiveSource(sourceGUID, sourceName, sourceFlags)
    local actor = DB:GetActor(segment, eGUID, eName, self:GetClass(eGUID), eFlags)
    if actor then
        actor.ccBreaks = (actor.ccBreaks or 0) + 1
        if DB.Data.overallSegment and DB.Data.overallSegment ~= segment then
            local ov = DB:GetActor(DB.Data.overallSegment, eGUID, eName, self:GetClass(eGUID), eFlags)
            if ov then ov.ccBreaks = (ov.ccBreaks or 0) + 1 end
        end
    end
end

-- A resurrection was cast by this source. Credit the resurrector — but only
-- during combat (battle res / in-fight rez), not post-wipe rezzes.
function Parser:ProcessResurrect(segment, sourceGUID, sourceName, sourceFlags)
    if not segment.inCombat then return end
    if not self:IsInGroup(sourceGUID) then return end
    local eGUID, eName, eFlags = self:GetEffectiveSource(sourceGUID, sourceName, sourceFlags)
    local actor = DB:GetActor(segment, eGUID, eName, self:GetClass(eGUID), eFlags)
    if actor then
        actor.resurrects = (actor.resurrects or 0) + 1
        if DB.Data.overallSegment and DB.Data.overallSegment ~= segment then
            local ov = DB:GetActor(DB.Data.overallSegment, eGUID, eName, self:GetClass(eGUID), eFlags)
            if ov then ov.resurrects = (ov.resurrects or 0) + 1 end
        end
    end
end

-- SPELL_HEAL_ABSORBED: a heal-absorb debuff (e.g. Necrotic Strike) swallowed a
-- heal. Track the denied amount on the healer (actor + per heal spell) so
-- healer numbers can show how much healing a mechanic ate.
-- Payload (12+): auraSpellId, auraName, auraSchool, healerGUID, healerName,
-- healerFlags, healerRaidFlags, healSpellId, healSpellName, healSchool, amount
function Parser:ProcessHealAbsorbed(segment, timestamp)
    local _, _, _, rawHealerGUID, rawHealerName, healerFlags, _, healSpellId, rawHealSpellName, _, rawAmount =
        select(12, CombatLogGetCurrentEventInfo())

    local healerGUID = safeStr(rawHealerGUID)
    if not healerGUID or not self:IsInGroup(healerGUID) then return end
    local amount = safeNum(rawAmount)
    if not amount or amount == 0 then return end

    local effGUID, effName, effFlags = self:GetEffectiveSource(healerGUID, safeStr(rawHealerName), healerFlags)
    local actor = DB:GetActor(segment, effGUID, effName, self:GetClass(effGUID), effFlags)
    if not actor then return end

    actor.healDenied = (actor.healDenied or 0) + amount

    local sid = safeNum(healSpellId)
    if sid then
        local healName = safeStr(rawHealSpellName) or ("Spell " .. sid)
        local info = Utils.GetSpellInfo(sid)
        local ability = DB:GetAbility(actor, sid, healName, info and info.icon)
        if ability then
            ability.healDenied = (ability.healDenied or 0) + amount
        end
    end

    if DB.Data.overallSegment and DB.Data.overallSegment ~= segment then
        local ov = DB:GetActor(DB.Data.overallSegment, effGUID, effName, self:GetClass(effGUID), effFlags)
        if ov then ov.healDenied = (ov.healDenied or 0) + amount end
    end
end

-- Shields that must not be credited as absorb/healing done: self-only cheat
-- death / mechanic shields whose numbers would wildly inflate the caster.
local IGNORED_SHIELDS = {
    [142862] = true, -- Ancient Barrier (Malkorok)
    [114556] = true, -- Purgatory (DK)
    [115069] = true, -- Stance of the Sturdy Ox (Monk stagger)
    [20711]  = true, -- Spirit of Redemption (Priest)
    [184553] = true, -- Soul Capacitor
    [357170] = true, -- Time Dilation
}

-- SPELL_ABSORBED has a variable payload depending on whether a source spell
-- was named — both branches happen to land on the same arg offsets for us.
function Parser:ProcessAbsorb(segment, timestamp, subEvent, sourceGUID, sourceName, sourceFlags,
                              destGUID, destName, destFlags)
    local args = {select(12, CombatLogGetCurrentEventInfo())}

    local rawCasterGUID, rawCasterName, casterFlags, casterRaidFlags
    local absorbSpellId, absorbSpellName, absorbSpellSchool
    local rawAmount

    -- SPELL_ABSORBED payload varies:
    --   With triggering spell (SPELL_*): args = trigSpellID, trigSpellName, trigSchool,
    --     casterGUID, casterName, casterFlags, casterRaidFlags, absSpellID, absName, absSchool, amount
    --   Without (SWING_*):               args = casterGUID, casterName, casterFlags, casterRaidFlags,
    --     absSpellID, absName, absSchool, amount
    -- Detect by checking if args[4] is a string (GUID) → melee form, or number/other → spell form.
    local argTypeOk, argType = pcall(type, args[4])
    if argTypeOk and argType == "string" then
        -- Melee/swing form — caster starts at args[1]
        rawCasterGUID, rawCasterName, casterFlags, casterRaidFlags = args[1], args[2], args[3], args[4]
        absorbSpellId, absorbSpellName, absorbSpellSchool = args[5], args[6], args[7]
        rawAmount = args[8]
    else
        -- Spell form — first 3 args are the triggering spell, caster starts at args[4]
        rawCasterGUID, rawCasterName, casterFlags, casterRaidFlags = args[4], args[5], args[6], args[7]
        absorbSpellId, absorbSpellName, absorbSpellSchool = args[8], args[9], args[10]
        rawAmount = args[11]
    end

    local casterGUID = safeStr(rawCasterGUID)
    local casterName = safeStr(rawCasterName)
    if not casterGUID or not self:IsInGroup(casterGUID) then return end

    local amount = safeNum(rawAmount)
    if not amount or amount == 0 then return end

    -- Skip self-only mechanic shields (cheat deaths, stagger, boss mechanics).
    local shieldId = safeNum(absorbSpellId)
    if shieldId and IGNORED_SHIELDS[shieldId] then return end

    -- Sanity cap for Dark Bargain-style shields: absurd values (> 4x the
    -- caster's max health) are mechanic artifacts, not real absorbs.
    if shieldId == 110913 then
        local ok, maxHp = pcall(UnitHealthMax, casterName)
        if ok and maxHp and maxHp > 0 and amount > maxHp * 4 then return end
    end

    local effCasterGUID, effCasterName = self:GetEffectiveSource(casterGUID, casterName, casterFlags)
    local casterClass = self:GetClass(effCasterGUID)

    local actor = DB:GetActor(segment, effCasterGUID, effCasterName, casterClass, casterFlags)
    if actor then
        actor.absorbs = actor.absorbs + amount
        actor.healing = actor.healing + amount
        segment.totalAbsorbs = segment.totalAbsorbs + amount
        segment.totalHealing = segment.totalHealing + amount

        -- Record the shield spell into the caster's healing spell breakdown so
        -- shields (Power Word: Shield etc.) show up in the heal tooltip / detail
        -- window on the CLEU path — previously only totals were credited and
        -- the spell list missed shields entirely.
        if shieldId then
            local shieldName = safeStr(absorbSpellName) or ("Spell " .. shieldId)
            local spellInfo = Utils.GetSpellInfo(shieldId)
            local ability = DB:GetAbility(actor, shieldId, shieldName, spellInfo and spellInfo.icon)
            if ability then
                ability.healing = ability.healing + amount
                ability.healingHits = ability.healingHits + 1
                ability.absorbs = (ability.absorbs or 0) + amount
                ability.absorbCount = (ability.absorbCount or 0) + 1
            end
        end
    end

    if DB.Data.overallSegment then
        local overallActor = DB:GetActor(DB.Data.overallSegment, effCasterGUID, effCasterName, casterClass, casterFlags)
        if overallActor then
            overallActor.absorbs = overallActor.absorbs + amount
            overallActor.healing = overallActor.healing + amount
        end
        DB.Data.overallSegment.totalAbsorbs = DB.Data.overallSegment.totalAbsorbs + amount
        DB.Data.overallSegment.totalHealing = DB.Data.overallSegment.totalHealing + amount
    end
end

-- Force refresh group GUIDs (public API)
function Parser:RefreshGroup()
    self:UpdateGroupGUIDs()
end

-- Get all group members (public API for debugging)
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
    if specIconID and guid then
        specIconGuidCache[specIconID] = guid
    end
end

function Parser:GetGUIDFromSpecIcon(specIconID)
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

-- Initialize on load
Parser:Initialize()
