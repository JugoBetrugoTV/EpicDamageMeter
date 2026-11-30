--[[
    EpicDamageMeter – Database
    Segment/actor storage, sorted retrieval, history persistence.
    Actors are keyed by GUID; each holds damage/healing/death counters.
]]

local ADDON_NAME, EDM = ...

EDM.Database = {}
local DB = EDM.Database
local C = EDM.Constants
local Utils = EDM.Utils

local function safeNumber(val, fallback)
    if val == nil then return fallback or 0 end
    if Utils and Utils.ResolveNumber then
        local n = Utils.ResolveNumber(val)
        return (n ~= 0 and n) or fallback or 0
    end
    return tonumber(val) or fallback or 0
end
function DB.CreateActorData(guid, name, class, flags)
    return {
        guid = guid,
        name = name,
        class = class or "UNKNOWN",
        flags = flags,

        -- Totals
        damage = 0,
        healing = 0,
        absorbs = 0,
        overhealing = 0,
        healDenied = 0,             -- healing eaten by heal-absorb debuffs (Necrotic etc.)
        damageTaken = 0,
        healingTaken = 0,

        -- Counts
        deaths = 0,
        kills = 0,
        interrupts = 0,
        dispels = 0,
        ccBreaks = 0,               -- crowd-control auras broken (e.g. early sheep break)
        resurrects = 0,             -- resurrection casts
        friendlyFire = 0,           -- damage dealt to friendly group members

        -- Extended tracking (extended modes)
        avoidableDamageTaken = 0,   -- damage taken from environmental / avoidable sources
        potionsUsed = 0,            -- number of combat potion casts
        potionList = {},            -- spellId -> count
        casts = 0,                  -- total spell casts (SPELL_CAST_SUCCESS)
        castSpells = {},            -- spellId -> {name, icon, count}
        enemyDamageTaken = 0,       -- populated on enemy actors

        -- Resource generation (SPELL_ENERGIZE / SPELL_PERIODIC_ENERGIZE).
        -- Classic-family only — Retail 12.0 CLEU is restricted.
        resourceByType = {},        -- [powerType] -> amount (0 Mana, 1 Rage, 3 Energy, 6 RunicPower)
        resourceSpells = {},        -- spellId -> {name, icon, amount, powerType}

        -- Extra CLEU metrics (Classic-family only)
        killCount = 0,              -- enemy deaths tallied under this name (frag entries only)
        buffUptime = 0,             -- total seconds this actor's buffs were active (union across targets)
        debuffUptime = 0,           -- total seconds this actor's debuffs were active
        buffUptimeSpells = {},      -- spellId -> {name, icon, uptime, actived, activedAt, ...}
        debuffUptimeSpells = {},    -- spellId -> {name, icon, uptime, actived, activedAt, ...}
        receivedBuffs = {},         -- "caster@spellId" -> same clock fields + caster (buffs put on this actor by others)
        damageTakenSpells = {},     -- spellId -> {name, icon, damage, hits} (per-spell damage taken, incl. melee)
        enemyHealingDone = 0,       -- healing done (populated on enemy actors)
        otherResourceGain = 0,      -- class resources gained (combo points, chi, holy power, runes…)
        alternatePowerGain = 0,     -- encounter alternate power gained
        defensiveCooldowns = 0,     -- defensive cooldown casts
        defensiveCdSpells = {},     -- spellId -> {name, icon, count}

        -- Threat (populated by Modules.Threat when THREAT display mode is used)
        threat = 0,
        threatStatus = 0,
        threatPercent = 0,
        threatIsTank = false,

        -- Activity tracking (for Activity tab)
        interruptSpells = {}, -- spellId -> {name, count}
        dispelSpells = {},    -- spellId -> {name, count, removedSpell}

        -- Time tracking. Damage and healing activity are tracked separately
        -- with different idle thresholds (3s for damage, 10s for healing), so
        -- DPS-over-activity and HPS-over-activity each reflect real throughput.
        activeTime = 0,         -- damage activity seconds
        activeTimeHeal = 0,     -- healing activity seconds
        lastActivity = 0,       -- last damage event time
        lastHealActivity = 0,   -- last heal event time

        -- Detailed breakdown
        abilities = {}, -- spellId -> ability data
        targets = {}, -- guid -> target data
        sources = {}, -- guid -> source data (for damage taken)

        -- Death log
        deathLog = {},

        -- Rolling buffer of the most recent damage-taken / heal events this
        -- actor received. Snapshotted into a death entry on death so we can show
        -- a play-by-play (what hit them, for how much, and the
        -- heals in between, with timestamps).
        recentEvents = {},

        -- Timeline data for graphs
        timeline = {
            damage = {},
            healing = {},
        },

        -- Pet tracking (if this actor has pets)
        pets = {},
        owner = nil, -- GUID of owner if this is a pet
    }
end

-- ── Tank avoidance ──
-- Mirrors the reference meter's per-tank avoidance table: one "overall"
-- bucket plus one bucket per attacking mob name, both with identical fields.
-- Only tanks get one (it is created lazily), because that is the only role
-- the reference tracks avoidance for.
local AVOIDANCE_FIELDS = {
    "ALL", "DODGE", "PARRY", "HITS", "ABSORB",
    "FULL_HIT", "FULL_ABSORBED", "PARTIAL_ABSORBED",
    "FULL_HIT_AMT", "PARTIAL_ABSORB_AMT", "ABSORB_AMT", "FULL_ABSORB_AMT",
    "BLOCKED_HITS", "BLOCKED_AMT",
}

-- Miss types the reference actually counts. Its bucket only has keys for
-- these three, and it guards on the key existing — so MISS/RESIST/IMMUNE and
-- friends are deliberately NOT part of avoidance. (BLOCK arrives as a normal
-- hit with a blocked amount, handled on the hit side.)
local AVOIDANCE_MISS_TYPES = { DODGE = true, PARRY = true, ABSORB = true }

function DB.CreateAvoidanceBucket()
    local t = {}
    for _, k in ipairs(AVOIDANCE_FIELDS) do t[k] = 0 end
    return t
end

local function getAvoidanceBuckets(actor, mobName)
    if not actor.avoidance then
        actor.avoidance = { overall = DB.CreateAvoidanceBucket() }
    end
    mobName = mobName or "Unknown"
    local mob = actor.avoidance[mobName]
    if not mob then
        mob = DB.CreateAvoidanceBucket()
        actor.avoidance[mobName] = mob
    end
    return actor.avoidance.overall, mob
end

-- A hit that landed on a tank. `isSwing` marks melee (the reference counts
-- HITS for melee swings only).
function DB:RecordAvoidanceHit(segment, guid, name, class, flags,
                               mobName, isSwing, blocked, absorbed, amount)
    if not segment or not guid then return end
    local function apply(seg)
        local actor = self:GetActor(seg, guid, name, class, flags)
        if not actor then return end
        local overall, mob = getAvoidanceBuckets(actor, mobName)
        for _, t in ipairs({ overall, mob }) do
            t.ALL = t.ALL + 1
            if isSwing then t.HITS = t.HITS + 1 end
            if blocked > 0 then
                t.BLOCKED_HITS = t.BLOCKED_HITS + 1
                t.BLOCKED_AMT = t.BLOCKED_AMT + blocked
            end
            if absorbed > 0 then
                -- partial absorb: some damage still got through
                t.ABSORB = t.ABSORB + 1
                t.PARTIAL_ABSORBED = t.PARTIAL_ABSORBED + 1
                t.PARTIAL_ABSORB_AMT = t.PARTIAL_ABSORB_AMT + absorbed
                t.ABSORB_AMT = t.ABSORB_AMT + absorbed
            else
                t.FULL_HIT = t.FULL_HIT + 1
                t.FULL_HIT_AMT = t.FULL_HIT_AMT + amount
            end
        end
    end
    apply(segment)
    if self.Data.overallSegment and self.Data.overallSegment ~= segment then
        apply(self.Data.overallSegment)
    end
end

-- An attack on a tank that never landed (dodged, parried, fully absorbed).
function DB:RecordAvoidanceMiss(segment, guid, name, class, flags,
                                mobName, missType, amountMissed)
    if not segment or not guid then return end
    if not AVOIDANCE_MISS_TYPES[missType] then return end
    local function apply(seg)
        local actor = self:GetActor(seg, guid, name, class, flags)
        if not actor then return end
        local overall, mob = getAvoidanceBuckets(actor, mobName)
        for _, t in ipairs({ overall, mob }) do
            t[missType] = t[missType] + 1
            if missType == "ABSORB" then
                -- a full absorb still counts as an incoming attack
                t.ALL = t.ALL + 1
                t.FULL_ABSORBED = t.FULL_ABSORBED + 1
                t.ABSORB_AMT = t.ABSORB_AMT + amountMissed
                t.FULL_ABSORB_AMT = t.FULL_ABSORB_AMT + amountMissed
            end
        end
    end
    apply(segment)
    if self.Data.overallSegment and self.Data.overallSegment ~= segment then
        apply(self.Data.overallSegment)
    end
end

-- Ability data structure
function DB.CreateAbilityData(spellId, spellName, spellIcon)
    return {
        spellId = spellId,
        name = spellName or "Unknown",
        icon = spellIcon,

        -- Damage
        damage = 0,
        damageHits = 0,        -- total hits (direct + periodic ticks)
        damageCrits = 0,
        damageTicks = 0,       -- periodic (DoT) ticks; these can't crit, so
                               -- they're excluded from the crit-rate denominator
                               -- (fixes diluted crit% on hybrids like Fireball)
        damageMin = 0,
        damageMax = 0,

        -- Normal vs Crit breakdown: separate count/total/min/max for non-crit
        -- and crit hits, so we can show avg/min/max per category.
        normalHits = 0,
        normalTotal = 0,
        normalMin = 0,
        normalMax = 0,
        critTotal = 0,
        critMin = 0,
        critMax = 0,

        -- Healing
        healing = 0,
        healingHits = 0,
        healingCrits = 0,
        overhealing = 0,

        -- Absorbs
        absorbs = 0,
        absorbCount = 0,

        -- Miss tracking
        misses = {
            MISS = 0,
            DODGE = 0,
            PARRY = 0,
            BLOCK = 0,
            RESIST = 0,
            ABSORB = 0,
            IMMUNE = 0,
            DEFLECT = 0,
            EVADE = 0,
            REFLECT = 0,
        },

        -- Targets
        targets = {},
    }
end

-- Target data structure
function DB.CreateTargetData(guid, name)
    return {
        guid = guid,
        name = name,
        damage = 0,
        healing = 0,
        hits = 0,
    }
end

-- Segment data structure
function DB.CreateSegment(segmentType, name)
    return {
        type = segmentType or C.SEGMENT_TYPE.CURRENT,
        name = name or "Segment",

        -- Timing
        startTime = nil,       -- Set when combat actually starts (GetTime base)
        -- Same moment on the wall clock. Combat-log timestamps use time(),
        -- startTime uses GetTime(), and the two bases cannot be subtracted
        -- from one another — this is the anchor that lets a death's log
        -- timestamp be expressed as "x seconds into the fight".
        startTimeWall = nil,
        endTime = nil,
        duration = 0,          -- Accumulated combat time only
        combatStartTime = nil, -- When current combat session started

        -- Combat state
        inCombat = false,

        -- Boss info (if applicable)
        bossName = nil,
        bossId = nil,
        difficultyId = nil,
        success = nil, -- nil = ongoing, true = kill, false = wipe

        -- Instance info
        instanceName = nil,
        instanceType = nil,

        -- Actors
        actors = {}, -- guid -> actor data

        -- Totals for quick access
        totalDamage = 0,
        totalHealing = 0,
        totalAbsorbs = 0,

        -- Timeline (for overall graph)
        timeline = {
            timestamps = {},
            damage = {},
            healing = {},
        },

        -- Deaths
        deaths = {},
    }
end

-- Death log entry
function DB.CreateDeathLogEntry(timestamp, victimGuid, victimName, killerName, spellId, spellName, damage, overkill, healthBefore)
    return {
        timestamp = timestamp,
        victimGuid = victimGuid,
        victimName = victimName,
        killerName = killerName,
        spellId = spellId,
        spellName = spellName or "Unknown",
        damage = damage or 0,
        overkill = overkill or 0,
        healthBefore = healthBefore or 0,
        lastHits = {}, -- Recent damage events before death
    }
end

-- Main data storage
DB.Data = {
    segments = {},
    currentSegment = nil,
    overallSegment = nil,
}

-- Initialize database
function DB:Initialize()
    -- Create overall segment
    self.Data.overallSegment = DB.CreateSegment(C.SEGMENT_TYPE.OVERALL, "Overall")

    -- Create current segment
    self:NewSegment()
end

-- Create new segment
function DB:NewSegment(name, segmentType, bossInfo)
    local segment = DB.CreateSegment(segmentType or C.SEGMENT_TYPE.CURRENT, name or "Current")

    if bossInfo then
        segment.bossName = bossInfo.name
        segment.bossId = bossInfo.id
        segment.difficultyId = bossInfo.difficultyId
        segment.type = C.SEGMENT_TYPE.BOSS
    end

    -- Get instance info
    local instance = Utils.GetInstanceInfo and Utils.GetInstanceInfo() or {}
    segment.instanceName = instance.name
    segment.instanceType = instance.type

    -- Set as current
    self.Data.currentSegment = segment

    -- Add to segment list (at beginning)
    table.insert(self.Data.segments, 1, segment)

    -- Trim old segments
    local maxSegments = (EDM.db and EDM.db.profile and EDM.db.profile.combat and EDM.db.profile.combat.maxSegments) or C.MAX_SEGMENTS
    while #self.Data.segments > maxSegments do
        table.remove(self.Data.segments)
    end

    return segment
end

-- End current segment
function DB:EndSegment(success)
    local segment = self.Data.currentSegment
    if not segment then return end

    -- One-shot close, the way the reference meter guards its whole combat-end
    -- routine: the first call sets the flag, every later call for the same
    -- fight returns immediately. Closing twice is what let a fight's duration
    -- be counted a second time.
    if segment.bIsClosed then return end
    segment.bIsClosed = true

    segment.endTime = GetTime()
    segment.startTime = segment.startTime or segment.endTime  -- Guard against nil startTime

    -- Finalize duration as ACTIVE combat time, not wall-clock. Wall-clock would
    -- include out-of-combat / RP gaps (e.g. a boss lingering at 0% for ~10s),
    -- which deflates DPS and makes the post-kill number lower than what was
    -- shown during the fight. Fold in the in-progress combat session (this runs
    -- on ENCOUNTER_END, before PLAYER_REGEN_ENABLED, so the session is usually
    -- still open) — OnCombatEnd then no-ops because we clear combatStartTime.
    if segment.combatStartTime then
        local start = tonumber(tostring(segment.combatStartTime)) or 0
        if start > 0 then
            segment.duration = (segment.duration or 0) + (segment.endTime - start)
        end
        segment.combatStartTime = nil
    end
    -- Fallback to wall-clock only if we never accumulated any active time.
    if (segment.duration or 0) <= 0 then
        segment.duration = segment.endTime - segment.startTime
    end

    segment.inCombat = false
    segment.success = success

    -- Close any aura intervals still open at combat end
    self:FinalizeAuraUptime(segment)
    if self.Data.overallSegment and self.Data.overallSegment ~= segment then
        self:FinalizeAuraUptime(self.Data.overallSegment)
    end

    -- Calculate final totals
    self:CalculateSegmentTotals(segment)
    self:ReleaseRuntimeState(segment)
end

-- Drop per-actor scratch data a finished segment no longer needs.
--
-- recentEvents is a rolling buffer that only exists to be snapshotted into a
-- death entry when someone dies — RecordDeath already copies what it needs.
-- Once the fight is over the buffer is dead weight, and we keep up to
-- maxSegments (25) finished fights in memory. In a 25-player raid that is
-- 25 fights x 25+ actors x a full event buffer each, which is a large part of
-- why the addon's memory grows into the hundreds of MB over a raid night
-- while sitting at a few MB outside of one.
--
-- The reference meter does exactly this at combat end, dropping its
-- equivalent buffer with the comment that it is being handed to the garbage
-- collector. Ours simply never was.
function DB:ReleaseRuntimeState(segment)
    if not segment or not segment.actors then return end
    for _, actor in pairs(segment.actors) do
        if actor.recentEvents then actor.recentEvents = nil end
    end
end

-- Calculate segment totals
function DB:CalculateSegmentTotals(segment)
    segment.totalDamage = 0
    segment.totalHealing = 0
    segment.totalAbsorbs = 0

    for _, actor in pairs(segment.actors) do
        segment.totalDamage = segment.totalDamage + actor.damage
        segment.totalHealing = segment.totalHealing + actor.healing
        segment.totalAbsorbs = segment.totalAbsorbs + actor.absorbs
    end
end

-- Get or create actor in segment
function DB:GetActor(segment, guid, name, class, flags)
    if not segment or not guid then return nil end

    if not segment.actors[guid] then
        segment.actors[guid] = DB.CreateActorData(guid, name, class, flags)
    end

    local actor = segment.actors[guid]

    -- Update name/class if provided
    if name and actor.name ~= name then
        actor.name = name
    end
    if class and class ~= "UNKNOWN" and actor.class == "UNKNOWN" then
        actor.class = class
    end
    if flags then
        actor.flags = flags
    end

    return actor
end

-- Get or create ability for actor
function DB:GetAbility(actor, spellId, spellName, spellIcon)
    if not actor or not spellId then return nil end

    if not actor.abilities[spellId] then
        actor.abilities[spellId] = DB.CreateAbilityData(spellId, spellName, spellIcon)
    end

    return actor.abilities[spellId]
end

-- Crit-relevant stats for a damage ability. DoT ticks (SPELL_PERIODIC_DAMAGE)
-- can't crit in Classic/TBC, so counting them in the denominator makes hybrid
-- spells like Fireball (direct hit + small DoT) read a falsely low crit rate.
-- Returns: directHits (excl. ticks), crits, critPct, ticks.
function DB.GetDamageCritStats(ability)
    local hits  = ability.damageHits or 0
    local ticks = ability.damageTicks or 0
    local crits = ability.damageCrits or 0
    local direct = hits - ticks
    if direct < 0 then direct = 0 end
    local pct = direct > 0 and (crits / direct * 100) or 0
    return direct, crits, pct, ticks
end

-- Per-spell breakdown: separate normal & crit stats plus damage-per-cast.
-- castCount is optional (from castSpells). Returns a table.
function DB.GetDamageBreakdown(ability, castCount)
    local nHits = ability.normalHits or 0
    local cHits = ability.damageCrits or 0
    local total = ability.damage or 0
    local bd = {
        normalHits = nHits,
        normalTotal = ability.normalTotal or 0,
        normalAvg = nHits > 0 and ((ability.normalTotal or 0) / nHits) or 0,
        normalMin = ability.normalMin or 0,
        normalMax = ability.normalMax or 0,
        critHits = cHits,
        critTotal = ability.critTotal or 0,
        critAvg = cHits > 0 and ((ability.critTotal or 0) / cHits) or 0,
        critMin = ability.critMin or 0,
        critMax = ability.critMax or 0,
        ticks = ability.damageTicks or 0,
        casts = castCount or 0,
        perCast = (castCount and castCount > 0) and (total / castCount) or 0,
    }
    return bd
end

-- Per-actor active time: sum of seconds the actor was actually doing things,
-- ignoring idle gaps so DPS/HPS over activity reflect real throughput (a late
-- joiner / early death / AFK isn't penalised by the full fight length). Damage
-- and healing use different idle thresholds: a gap longer than the threshold
-- isn't counted as active.
local DMG_ACTIVITY_GAP  = 3   -- damage: idle after 3s
local HEAL_ACTIVITY_GAP = 10  -- healing: idle after 10s
function DB:BumpActivity(actor, isHeal)
    if not actor then return end
    local now = GetTime()
    if isHeal then
        local last = actor.lastHealActivity or 0
        if last > 0 then
            local delta = now - last
            if delta > 0 and delta <= HEAL_ACTIVITY_GAP then
                actor.activeTimeHeal = (actor.activeTimeHeal or 0) + delta
            end
        end
        actor.lastHealActivity = now
    else
        local last = actor.lastActivity or 0
        if last > 0 then
            local delta = now - last
            if delta > 0 and delta <= DMG_ACTIVITY_GAP then
                actor.activeTime = (actor.activeTime or 0) + delta
            end
        end
        actor.lastActivity = now
    end
end

-- Time to divide an actor's total by for DPS/HPS. Honors the
-- display.useActivityTime setting (default off = whole-segment duration, which
-- matches Warcraft Logs). When on, uses the actor's own active time — damage
-- activity for damage modes, healing activity for healing modes.
function DB:GetActorTime(actor, segment, isHeal)
    local useActivity = EDM.db and EDM.db.profile and EDM.db.profile.display
        and EDM.db.profile.display.useActivityTime
    if useActivity and actor then
        local t = isHeal and (actor.activeTimeHeal or 0) or (actor.activeTime or 0)
        if t > 0 then return t end
    end
    return self:GetSegmentDuration(segment)
end

-- Record damage. `amount` arrives with overkill already handled by the
-- parser (subtracted only inside instances, matching the reference meter) —
-- do not adjust it again here.
function DB:RecordDamage(segment, sourceGuid, sourceName, sourceClass, sourceFlags,
                         destGuid, destName, destFlags,
                         spellId, spellName, spellIcon, amount, overkill, school, critical, isPeriodic)
    if not segment then return end

    local actor = self:GetActor(segment, sourceGuid, sourceName, sourceClass, sourceFlags)
    if not actor then return end

    actor.damage = actor.damage + amount
    self:BumpActivity(actor)
    segment.totalDamage = segment.totalDamage + amount

    -- Per-school damage tally (drives the optional color-by-school bars).
    if school then
        local schools = actor.schools
        if not schools then schools = {}; actor.schools = schools end
        schools[school] = (schools[school] or 0) + amount
    end

    -- Also update overall
    if self.Data.overallSegment then
        local overallActor = self:GetActor(self.Data.overallSegment, sourceGuid, sourceName, sourceClass, sourceFlags)
        if overallActor then
            overallActor.damage = overallActor.damage + amount
            self:BumpActivity(overallActor)
            -- Mirror targets so the Overall segment shows them too
            if destGuid then
                if not overallActor.targets[destGuid] then
                    overallActor.targets[destGuid] = DB.CreateTargetData(destGuid, destName)
                end
                overallActor.targets[destGuid].damage = overallActor.targets[destGuid].damage + amount
                overallActor.targets[destGuid].hits = overallActor.targets[destGuid].hits + 1
            end
        end
        self.Data.overallSegment.totalDamage = self.Data.overallSegment.totalDamage + amount
    end

    -- Record ability breakdown. ALWAYS on: the old profile gate silently
    -- disabled all per-spell data when profile.advanced was missing, leaving
    -- tooltips/browser empty (only zero-damage miss entries survived).
    do
        local ability = self:GetAbility(actor, spellId, spellName, spellIcon)
        if ability then
            ability.damage = ability.damage + amount
            ability.damageHits = ability.damageHits + 1
            if isPeriodic then
                ability.damageTicks = (ability.damageTicks or 0) + 1
            end
            -- Normal vs Crit breakdown. DoT ticks count as normal hits (they
            -- can't crit).
            if critical then
                ability.damageCrits = ability.damageCrits + 1
                ability.critTotal = (ability.critTotal or 0) + amount
                if amount > (ability.critMax or 0) then ability.critMax = amount end
                if (ability.critMin or 0) == 0 or amount < ability.critMin then ability.critMin = amount end
            else
                ability.normalHits = (ability.normalHits or 0) + 1
                ability.normalTotal = (ability.normalTotal or 0) + amount
                if amount > (ability.normalMax or 0) then ability.normalMax = amount end
                if (ability.normalMin or 0) == 0 or amount < ability.normalMin then ability.normalMin = amount end
            end
            if amount > ability.damageMax then
                ability.damageMax = amount
            end
            if ability.damageMin == 0 or amount < ability.damageMin then
                ability.damageMin = amount
            end

            -- Record target
            if not ability.targets[destGuid] then
                ability.targets[destGuid] = DB.CreateTargetData(destGuid, destName)
            end
            ability.targets[destGuid].damage = ability.targets[destGuid].damage + amount
            ability.targets[destGuid].hits = ability.targets[destGuid].hits + 1
        end
    end

    -- Record target for actor (always on, same reasoning as abilities)
    if destGuid then
        if not actor.targets[destGuid] then
            actor.targets[destGuid] = DB.CreateTargetData(destGuid, destName)
        end
        actor.targets[destGuid].damage = actor.targets[destGuid].damage + amount
        actor.targets[destGuid].hits = actor.targets[destGuid].hits + 1
    end
end

-- Record healing
function DB:RecordHealing(segment, sourceGuid, sourceName, sourceClass, sourceFlags,
                          destGuid, destName, destFlags,
                          spellId, spellName, spellIcon, amount, overhealing, critical)
    if not segment then return end

    local actor = self:GetActor(segment, sourceGuid, sourceName, sourceClass, sourceFlags)
    if not actor then return end

    local effectiveHeal = amount - (overhealing or 0)

    -- Update totals
    actor.healing = actor.healing + effectiveHeal
    actor.overhealing = actor.overhealing + (overhealing or 0)
    self:BumpActivity(actor, true)
    segment.totalHealing = segment.totalHealing + effectiveHeal

    -- Also update overall
    if self.Data.overallSegment then
        local overallActor = self:GetActor(self.Data.overallSegment, sourceGuid, sourceName, sourceClass, sourceFlags)
        if overallActor then
            overallActor.healing = overallActor.healing + effectiveHeal
            overallActor.overhealing = overallActor.overhealing + (overhealing or 0)
            self:BumpActivity(overallActor, true)
            -- Mirror heal targets for the Overall segment
            if destGuid and effectiveHeal > 0 then
                if not overallActor.targets[destGuid] then
                    overallActor.targets[destGuid] = DB.CreateTargetData(destGuid, destName)
                end
                overallActor.targets[destGuid].healing = overallActor.targets[destGuid].healing + effectiveHeal
                overallActor.targets[destGuid].hits = overallActor.targets[destGuid].hits + 1
            end
        end
        self.Data.overallSegment.totalHealing = self.Data.overallSegment.totalHealing + effectiveHeal
    end

    -- Record ability breakdown (always on)
    do
        local ability = self:GetAbility(actor, spellId, spellName, spellIcon)
        if ability then
            ability.healing = ability.healing + effectiveHeal
            ability.overhealing = ability.overhealing + (overhealing or 0)
            ability.healingHits = ability.healingHits + 1
            if critical then
                ability.healingCrits = ability.healingCrits + 1
            end
        end
    end

    -- Record heal target (who received the healing) — without this, the
    -- Targets section only ever worked for damage modes.
    if destGuid and effectiveHeal > 0 then
        if not actor.targets[destGuid] then
            actor.targets[destGuid] = DB.CreateTargetData(destGuid, destName)
        end
        actor.targets[destGuid].healing = actor.targets[destGuid].healing + effectiveHeal
        actor.targets[destGuid].hits = actor.targets[destGuid].hits + 1
    end

    -- Record healing received
    local destActor = self:GetActor(segment, destGuid, destName, nil, destFlags)
    if destActor then
        destActor.healingTaken = destActor.healingTaken + effectiveHeal
    end
    -- ... and on Overall, which otherwise showed no Healing Taken at all.
    if destActor and self.Data.overallSegment and self.Data.overallSegment ~= segment then
        local ovDest = self:GetActor(self.Data.overallSegment, destGuid, destName, nil, destFlags)
        if ovDest then ovDest.healingTaken = ovDest.healingTaken + effectiveHeal end
    end
end

-- Record resource generation (SPELL_ENERGIZE / SPELL_PERIODIC_ENERGIZE).
-- amount = power restored, powerType = Enum.PowerType number.
-- Plain functions rather than closures built inside the Record* calls: energize
-- events arrive constantly (every energy/mana/rage tick of every group
-- member), and a closure per call is a steady stream of garbage.
local function applyResource(seg, sourceGuid, sourceName, sourceClass, sourceFlags,
                             spellId, spellName, spellIcon, amount, powerType)
    local actor = DB:GetActor(seg, sourceGuid, sourceName, sourceClass, sourceFlags)
    if not actor then return end
    actor.resourceByType = actor.resourceByType or {}
    actor.resourceByType[powerType] = (actor.resourceByType[powerType] or 0) + amount
    -- Per-spell breakdown
    actor.resourceSpells = actor.resourceSpells or {}
    local entry = actor.resourceSpells[spellId]
    if not entry then
        entry = { name = spellName or "?", icon = spellIcon, amount = 0, powerType = powerType }
        actor.resourceSpells[spellId] = entry
    end
    entry.amount = entry.amount + amount
end

function DB:RecordResource(segment, sourceGuid, sourceName, sourceClass, sourceFlags,
                           spellId, spellName, spellIcon, amount, powerType)
    if not segment or not amount or amount <= 0 then return end

    applyResource(segment, sourceGuid, sourceName, sourceClass, sourceFlags,
                  spellId, spellName, spellIcon, amount, powerType)
    if self.Data.overallSegment and self.Data.overallSegment ~= segment then
        applyResource(self.Data.overallSegment, sourceGuid, sourceName, sourceClass, sourceFlags,
                      spellId, spellName, spellIcon, amount, powerType)
    end
end

local function bumpField(seg, sourceGuid, sourceName, sourceClass, sourceFlags, field, amount)
    local actor = DB:GetActor(seg, sourceGuid, sourceName, sourceClass, sourceFlags)
    if actor then actor[field] = (actor[field] or 0) + amount end
end

-- Add `amount` to a numeric actor field on both the segment and Overall.
function DB:RecordSimple(segment, sourceGuid, sourceName, sourceClass, sourceFlags, field, amount)
    if not segment or not amount or amount == 0 then return end
    bumpField(segment, sourceGuid, sourceName, sourceClass, sourceFlags, field, amount)
    if self.Data.overallSegment and self.Data.overallSegment ~= segment then
        bumpField(self.Data.overallSegment, sourceGuid, sourceName, sourceClass, sourceFlags, field, amount)
    end
end

-- Record an enemy death ("frags"). The reference meter tallies these by the
-- DEAD UNIT'S NAME — one row per enemy name with a kill count — not by which
-- player landed the final hit. Same-name mobs therefore aggregate, so the
-- entry is keyed by name rather than GUID.
function DB:RecordFrag(segment, enemyName)
    if not segment or not enemyName then return end
    local key = "frag:" .. enemyName
    local function bump(seg)
        local actor = seg.actors[key]
        if not actor then
            actor = DB.CreateActorData(key, enemyName, "ENEMY")
            actor.isEnemy = true
            actor.isFrag = true
            seg.actors[key] = actor
        end
        actor.killCount = (actor.killCount or 0) + 1
    end
    bump(segment)
    if self.Data.overallSegment and self.Data.overallSegment ~= segment then
        bump(self.Data.overallSegment)
    end
end

-- Aura uptime tracking.
--
-- ONE running clock per spell — not a per-target reference count. `activedAt`
-- marks the start of the currently open interval:
--   apply    : opens the interval (for debuffs, an application while the clock
--              already runs closes the open interval first, then reopens)
--   refresh  : closes and immediately reopens the interval, counting a refresh
--   remove   : closes the interval
-- A consequence worth knowing: with the same debuff on several targets, the
-- clock stops on the FIRST removal even though other targets still carry it,
-- so multi-target uptime reads lower than true coverage. That is intentional —
-- it keeps the numbers identical to the reference meter.
local function auraGet(actor, isDebuff, spellId)
    local pool = isDebuff and actor.debuffUptimeSpells or actor.buffUptimeSpells
    return pool, pool and pool[spellId]
end

-- Fold the open interval into the totals. Returns nothing; leaves the clock open.
local function auraCloseInterval(actor, e, isDebuff, now)
    if not (e.actived and e.activedAt) then return end
    local dur = now - e.activedAt
    if dur > 0 then
        e.uptime = (e.uptime or 0) + dur
        if isDebuff then
            actor.debuffUptime = (actor.debuffUptime or 0) + dur
        else
            actor.buffUptime = (actor.buffUptime or 0) + dur
        end
    end
end

local function auraApply(actor, isDebuff, spellId, spellName, spellIcon, now)
    local pool, e = auraGet(actor, isDebuff, spellId)
    if not pool then return end
    if not e then
        e = { name = spellName or "?", icon = spellIcon, uptime = 0,
              actived = false, activedAt = nil,
              appliedAmt = 0, refreshAmt = 0, activedAmt = 0 }
        pool[spellId] = e
    end
    -- Debuffs only: re-applying while the clock runs banks the open stretch.
    if isDebuff then
        auraCloseInterval(actor, e, isDebuff, now)
    end
    e.actived = true
    e.activedAmt = (e.activedAmt or 0) + 1
    e.appliedAmt = (e.appliedAmt or 0) + 1
    e.activedAt = now
end

local function auraRefresh(actor, isDebuff, spellId, now)
    local _, e = auraGet(actor, isDebuff, spellId)
    if not e then return end
    if e.actived and e.activedAt then
        auraCloseInterval(actor, e, isDebuff, now)
        e.refreshAmt = (e.refreshAmt or 0) + 1
    end
    e.actived = true
    e.activedAt = now
end

local function auraRemove(actor, isDebuff, spellId, now)
    local _, e = auraGet(actor, isDebuff, spellId)
    if not e then return end
    auraCloseInterval(actor, e, isDebuff, now)
    e.actived = false
    e.activedAt = nil
end

-- Shared dispatcher: applies `fn` to the actor in the segment and in Overall.
function DB:RecordAura(segment, sourceGuid, sourceName, sourceClass, sourceFlags, fn)
    if not segment then return end
    local function apply(seg)
        local actor = self:GetActor(seg, sourceGuid, sourceName, sourceClass, sourceFlags)
        if actor then fn(actor) end
    end
    apply(segment)
    if self.Data.overallSegment and self.Data.overallSegment ~= segment then
        apply(self.Data.overallSegment)
    end
end

function DB:RecordAuraApply(segment, sourceGuid, sourceName, sourceClass, sourceFlags,
                            destGuid, spellId, spellName, spellIcon, isDebuff, now)
    self:RecordAura(segment, sourceGuid, sourceName, sourceClass, sourceFlags, function(actor)
        auraApply(actor, isDebuff, spellId, spellName, spellIcon, now)
    end)
end

function DB:RecordAuraRefresh(segment, sourceGuid, sourceName, sourceClass, sourceFlags,
                              destGuid, spellId, isDebuff, now)
    self:RecordAura(segment, sourceGuid, sourceName, sourceClass, sourceFlags, function(actor)
        auraRefresh(actor, isDebuff, spellId, now)
    end)
end

function DB:RecordAuraRemove(segment, sourceGuid, sourceName, sourceClass, sourceFlags,
                             destGuid, spellId, isDebuff, now)
    self:RecordAura(segment, sourceGuid, sourceName, sourceClass, sourceFlags, function(actor)
        auraRemove(actor, isDebuff, spellId, now)
    end)
end

-- Buffs another player put on this actor ("Spell [Caster]" rows in the
-- receiver's buff list; the reference keys these sourceName@spellId). The
-- clock is the regular buff clock, and closed intervals also add to the
-- RECEIVER's buffUptime total — exactly what the reference does.
-- phase: "apply" | "refresh" | "remove"
function DB:RecordReceivedBuff(segment, destGuid, destName, destClass, destFlags,
                               casterName, spellId, spellName, spellIcon, phase, now)
    if not segment or not spellId or not casterName then return end
    local key = tostring(casterName) .. "@" .. tostring(spellId)
    local function apply(seg)
        local actor = self:GetActor(seg, destGuid, destName, destClass, destFlags)
        if not actor then return end
        actor.receivedBuffs = actor.receivedBuffs or {}
        local e = actor.receivedBuffs[key]
        if phase == "apply" then
            if not e then
                e = { name = spellName or "?", icon = spellIcon, caster = casterName,
                      uptime = 0, actived = false, activedAt = nil,
                      appliedAmt = 0, refreshAmt = 0, activedAmt = 0 }
                actor.receivedBuffs[key] = e
            end
            e.actived = true
            e.activedAmt = (e.activedAmt or 0) + 1
            e.appliedAmt = (e.appliedAmt or 0) + 1
            e.activedAt = now
        elseif not e then
            return
        elseif phase == "refresh" then
            if e.actived and e.activedAt then
                auraCloseInterval(actor, e, false, now)
                e.refreshAmt = (e.refreshAmt or 0) + 1
            end
            e.actived = true
            e.activedAt = now
        else -- remove
            auraCloseInterval(actor, e, false, now)
            e.actived = false
            e.activedAt = nil
        end
    end
    apply(segment)
    if self.Data.overallSegment and self.Data.overallSegment ~= segment then
        apply(self.Data.overallSegment)
    end
end

-- ── Boss debuffs on group members ("Auras & Void Zones") ──
-- The reference meter lists one row per hostile debuff placed on the group,
-- each carrying that aura's uptime and the damage its spell dealt — it is a
-- per-AURA view, not a per-player one. Entries are keyed by spell id and reuse
-- the debuff clock above, so `entry.debuffUptime` is the aura's uptime and
-- `entry.damage` the damage it did.
function DB:GetBossDebuff(segment, spellId, spellName, spellIcon)
    if not segment or not spellId then return nil end
    local key = "bossdebuff:" .. spellId
    local actor = segment.actors[key]
    if not actor then
        actor = DB.CreateActorData(key, spellName or ("Spell " .. spellId), "ENEMY")
        actor.isEnemy = true
        actor.isBossDebuff = true
        actor.spellId = spellId
        actor.icon = spellIcon
        segment.actors[key] = actor
    end
    if spellName and actor.name ~= spellName then actor.name = spellName end
    if spellIcon and not actor.icon then actor.icon = spellIcon end
    return actor
end

-- phase: "apply" | "refresh" | "remove"
function DB:RecordBossDebuffAura(segment, spellId, spellName, spellIcon, phase, now)
    if not segment or not spellId then return end
    local function apply(seg)
        local e = self:GetBossDebuff(seg, spellId, spellName, spellIcon)
        if not e then return end
        if phase == "apply" then
            auraApply(e, true, spellId, spellName, spellIcon, now)
        elseif phase == "refresh" then
            auraRefresh(e, true, spellId, now)
        else
            auraRemove(e, true, spellId, now)
        end
    end
    apply(segment)
    if self.Data.overallSegment and self.Data.overallSegment ~= segment then
        apply(self.Data.overallSegment)
    end
end

-- Damage from a hostile spell that is also tracked as a boss debuff. Only bumps
-- entries that already exist, so ordinary mob melee never becomes a "void zone".
function DB:AddBossDebuffDamage(segment, spellId, amount)
    if not segment or not spellId or not amount or amount <= 0 then return end
    local key = "bossdebuff:" .. spellId
    local function bump(seg)
        local e = seg.actors[key]
        if e then e.damage = (e.damage or 0) + amount end
    end
    bump(segment)
    if self.Data.overallSegment and self.Data.overallSegment ~= segment then
        bump(self.Data.overallSegment)
    end
end

-- Close every still-open aura interval at combat end so the last stretch of
-- uptime (aura still active when the fight ends) is counted.
function DB:FinalizeAuraUptime(segment)
    if not segment or not segment.actors then return end
    local now = GetTime()
    local combatTime = math.floor(self:GetSegmentDuration(segment) or 0)
    local oneHour = EDM.OneHourAuras
    for _, actor in pairs(segment.actors) do
        -- Explicit per-pool loop: a nil first entry would make ipairs stop
        -- immediately and silently skip the debuff pool. receivedBuffs runs
        -- the buff clock (its intervals feed buffUptime).
        for _, spec in ipairs({ { actor.buffUptimeSpells, false },
                                { actor.debuffUptimeSpells, true },
                                { actor.receivedBuffs, false } }) do
            local pool, isDebuff = spec[1], spec[2]
            if pool then
                for _, e in pairs(pool) do
                    auraCloseInterval(actor, e, isDebuff, now)
                    e.actived = false
                    e.activedAt = nil
                end
            end
        end

        -- One-hour self-buffs at 100% uptime are noise (always-on auras);
        -- the reference culls them from the list and total at combat end.
        if oneHour and not actor.isEnemy and actor.buffUptimeSpells and combatTime > 0 then
            for spellId, e in pairs(actor.buffUptimeSpells) do
                if oneHour[spellId] and math.floor(e.uptime or 0) >= combatTime then
                    actor.buffUptime = math.max(0, (actor.buffUptime or 0) - (e.uptime or 0))
                    actor.buffUptimeSpells[spellId] = nil
                end
            end
        end
    end
end

-- Record death
-- Max events kept in the rolling "what happened before death" buffer, and the
-- number of most-recent events snapshotted into a death entry (count-based).
local RECENT_EVENT_MAX = 24
local DEATH_EVENT_COUNT = 16  -- last N events shown in a death recap

-- Append a damage-taken / heal event to an actor's rolling recent-events buffer.
-- Cheap and bounded; only called for group members (the only ones we recap).
function DB:PushRecentEvent(actor, timestamp, spellName, spellIcon, amount, sourceName, isHeal)
    if not actor then return end
    local buf = actor.recentEvents
    if not buf then buf = {}; actor.recentEvents = buf end
    buf[#buf + 1] = {
        t = timestamp or GetTime(),
        spell = spellName or "?",
        icon = spellIcon,
        amount = amount or 0,
        source = sourceName,
        isHeal = isHeal and true or false,
    }
    -- Trim in batches, not every push: table.remove(buf, 1) is O(n) and this
    -- fires on every hit/heal to every group member. Let it grow to 2x cap,
    -- then keep the newest cap entries in one pass (cheap amortized — important
    -- for big raids where EDM's light footprint matters).
    if #buf > RECENT_EVENT_MAX * 2 then
        local keep, n = {}, 0
        for i = #buf - RECENT_EVENT_MAX + 1, #buf do
            n = n + 1
            keep[n] = buf[i]
        end
        actor.recentEvents = keep
    end
end

function DB:RecordDeath(segment, timestamp, victimGuid, victimName, killerName, spellId, spellName, damage, overkill)
    if not segment then return end

    local actor = segment.actors[victimGuid]
    if actor then
        actor.deaths = actor.deaths + 1

        -- Create death log entry
        local deathEntry = DB.CreateDeathLogEntry(
            timestamp, victimGuid, victimName, killerName,
            spellId, spellName, damage, overkill
        )

        -- Snapshot the last DEATH_EVENT_COUNT events into the death entry as the
        -- play-by-play timeline (count-based).
        local hits = {}
        local buf = actor.recentEvents
        if buf then
            local startIdx = math.max(1, #buf - DEATH_EVENT_COUNT + 1)
            for i = startIdx, #buf do
                local ev = buf[i]
                if ev then
                    hits[#hits + 1] = {
                        t = ev.t, spell = ev.spell, icon = ev.icon,
                        amount = ev.amount, source = ev.source, isHeal = ev.isHeal,
                    }
                end
            end
        end
        deathEntry.lastHits = hits
        -- Derive the killing blow from the last damage event if the caller
        -- didn't supply one (Classic ProcessDeath has no killing-blow args).
        if (not deathEntry.spellName or deathEntry.spellName == "Unknown") then
            for i = #hits, 1, -1 do
                if not hits[i].isHeal then
                    deathEntry.spellName = hits[i].spell
                    deathEntry.damage = hits[i].amount
                    deathEntry.killerName = hits[i].source
                    deathEntry.icon = hits[i].icon
                    break
                end
            end
        end
        -- Fresh buffer for the next life.
        actor.recentEvents = {}

        table.insert(actor.deathLog, 1, deathEntry)

        -- Limit death log size (guarded for Retail compatibility)
        while #actor.deathLog > (C.MAX_DEATH_LOG_ENTRIES or 20) do
            table.remove(actor.deathLog)
        end
    end

    -- Add to segment deaths
    table.insert(segment.deaths, {
        timestamp = timestamp,
        victimGuid = victimGuid,
        victimName = victimName,
        killerName = killerName,
    })
end

-- Record interrupt
function DB:RecordInterrupt(segment, sourceGuid, sourceName, sourceClass, sourceFlags, spellId, spellName, extraSpellId, extraSpellName)
    if not segment then return end

    local actor = self:GetActor(segment, sourceGuid, sourceName, sourceClass, sourceFlags)
    if actor then
        actor.interrupts = actor.interrupts + 1
        -- Track the interrupt spell used
        if spellId then
            if not actor.interruptSpells then actor.interruptSpells = {} end
            if not actor.interruptSpells[spellId] then
                local spellInfo = EDM.Utils.GetSpellInfo(spellId)
                actor.interruptSpells[spellId] = {
                    name = spellName or (spellInfo and spellInfo.name) or "Unknown",
                    count = 0,
                    icon = spellInfo and spellInfo.icon,
                    interruptedSpell = extraSpellName or "Unknown"
                }
            end
            actor.interruptSpells[spellId].count = actor.interruptSpells[spellId].count + 1
        end
    end

    -- Overall
    if self.Data.overallSegment then
        local overallActor = self:GetActor(self.Data.overallSegment, sourceGuid, sourceName, sourceClass, sourceFlags)
        if overallActor then
            overallActor.interrupts = overallActor.interrupts + 1
            if spellId then
                if not overallActor.interruptSpells then overallActor.interruptSpells = {} end
                if not overallActor.interruptSpells[spellId] then
                    local spellInfo = EDM.Utils.GetSpellInfo(spellId)
                    overallActor.interruptSpells[spellId] = {
                        name = spellName or (spellInfo and spellInfo.name) or "Unknown",
                        count = 0,
                        icon = spellInfo and spellInfo.icon,
                        interruptedSpell = extraSpellName or "Unknown"
                    }
                end
                overallActor.interruptSpells[spellId].count = overallActor.interruptSpells[spellId].count + 1
            end
        end
    end
end

-- Record dispel
function DB:RecordDispel(segment, sourceGuid, sourceName, sourceClass, sourceFlags, spellId, spellName, extraSpellId, extraSpellName)
    if not segment then return end

    local actor = self:GetActor(segment, sourceGuid, sourceName, sourceClass, sourceFlags)
    if actor then
        actor.dispels = actor.dispels + 1
        -- Track the dispel spell used
        if spellId then
            if not actor.dispelSpells then actor.dispelSpells = {} end
            if not actor.dispelSpells[spellId] then
                local spellInfo = EDM.Utils.GetSpellInfo(spellId)
                actor.dispelSpells[spellId] = {
                    name = spellName or (spellInfo and spellInfo.name) or "Unknown",
                    count = 0,
                    icon = spellInfo and spellInfo.icon,
                    removedSpell = extraSpellName or "Unknown"
                }
            end
            actor.dispelSpells[spellId].count = actor.dispelSpells[spellId].count + 1
        end
    end

    -- Overall
    if self.Data.overallSegment then
        local overallActor = self:GetActor(self.Data.overallSegment, sourceGuid, sourceName, sourceClass, sourceFlags)
        if overallActor then
            overallActor.dispels = overallActor.dispels + 1
            if spellId then
                if not overallActor.dispelSpells then overallActor.dispelSpells = {} end
                if not overallActor.dispelSpells[spellId] then
                    local spellInfo = EDM.Utils.GetSpellInfo(spellId)
                    overallActor.dispelSpells[spellId] = {
                        name = spellName or (spellInfo and spellInfo.name) or "Unknown",
                        count = 0,
                        icon = spellInfo and spellInfo.icon,
                        removedSpell = extraSpellName or "Unknown"
                    }
                end
                overallActor.dispelSpells[spellId].count = overallActor.dispelSpells[spellId].count + 1
            end
        end
    end
end

-- Add timeline data point (safe access for Retail compatibility)
function DB:AddTimelinePoint(segment, timestamp, damage, healing)
    if not segment then return end
    if not (EDM.db and EDM.db.profile and EDM.db.profile.advanced and EDM.db.profile.advanced.recordTimeline) then return end

    local timeline = segment.timeline
    if not timeline then return end
    table.insert(timeline.timestamps, timestamp)
    table.insert(timeline.damage, damage)
    table.insert(timeline.healing, healing)

    -- Limit data points (batch trim for performance)
    local maxPts = C.MAX_GRAPH_POINTS or 600
    local excess = #timeline.timestamps - maxPts
    if excess > 0 then
        local newLen = #timeline.timestamps - excess
        for i = 1, newLen do
            timeline.timestamps[i] = timeline.timestamps[i + excess]
            timeline.damage[i] = timeline.damage[i + excess]
            timeline.healing[i] = timeline.healing[i + excess]
        end
        for i = newLen + 1, #timeline.timestamps do
            timeline.timestamps[i] = nil
            timeline.damage[i] = nil
            timeline.healing[i] = nil
        end
    end
end

-- Safe comparison that handles Secret Values (tainted numbers).
-- Returns true if val is non-nil and > 0, false otherwise.
local function safeGT0(val)
    if val == nil then return false end
    local ok, result = pcall(function() return val > 0 end)
    if ok then return result end
    -- Comparison failed = tainted secret number = has data
    return true
end

-- Safe greater-than comparison for sorting. Returns true if a > b.
local function safeGT(a, b)
    local ok, result = pcall(function() return a > b end)
    if ok then return result end
    -- If comparison fails (tainted), treat as equal
    return false
end

-- Get sorted actors for display
function DB:GetSortedActors(segment, mode)
    if not segment then return {} end

    -- Determine which field to check for this mode
    local sortKey
    if mode == C.DISPLAY_MODE.DAMAGE_DONE or mode == C.DISPLAY_MODE.DPS then
        sortKey = "damage"
    elseif mode == C.DISPLAY_MODE.HEALING_DONE or mode == C.DISPLAY_MODE.HPS then
        sortKey = "healing"
    elseif mode == C.DISPLAY_MODE.DAMAGE_TAKEN then
        sortKey = "damageTaken"
    elseif mode == C.DISPLAY_MODE.DEATHS then
        sortKey = "deaths"
    elseif mode == C.DISPLAY_MODE.INTERRUPTS then
        sortKey = "interrupts"
    elseif mode == C.DISPLAY_MODE.DISPELS then
        sortKey = "dispels"
    elseif mode == C.DISPLAY_MODE.ABSORBS then
        sortKey = "absorbs"
    elseif mode == C.DISPLAY_MODE.OVERHEALING then
        sortKey = "overhealing"
    elseif mode == C.DISPLAY_MODE.THREAT then
        sortKey = "threat"
    elseif mode == C.DISPLAY_MODE.ENEMY_DAMAGE_TAKEN then
        sortKey = "damageTaken"
    elseif mode == C.DISPLAY_MODE.AVOIDABLE_DAMAGE_TAKEN then
        sortKey = "avoidableDamageTaken"
    elseif mode == C.DISPLAY_MODE.POTIONS then
        sortKey = "potionsUsed"
    elseif mode == C.DISPLAY_MODE.CC_BREAKS then
        sortKey = "ccBreaks"
    elseif mode == C.DISPLAY_MODE.RESURRECTS then
        sortKey = "resurrects"
    elseif mode == C.DISPLAY_MODE.FRIENDLY_FIRE then
        sortKey = "friendlyFire"
    elseif mode == C.DISPLAY_MODE.HEALING_TAKEN then
        sortKey = "healingTaken"
    elseif mode == C.DISPLAY_MODE.CASTS then
        sortKey = "casts"
    elseif mode == C.DISPLAY_MODE.KILLING_BLOWS then
        sortKey = "killCount"
    elseif mode == C.DISPLAY_MODE.ABSORBED_HEALING then
        sortKey = "healDenied"
    elseif mode == C.DISPLAY_MODE.BUFF_UPTIME then
        sortKey = "buffUptime"
    elseif mode == C.DISPLAY_MODE.DEBUFF_UPTIME then
        sortKey = "debuffUptime"
    elseif mode == C.DISPLAY_MODE.VOIDZONE_DAMAGE then
        sortKey = "damage"
    elseif mode == C.DISPLAY_MODE.DAMAGE_TAKEN_BY_SPELL then
        -- One row per SPELL the group was hit by, aggregated across all group
        -- members — the reference's by-spell view is a spell list, not a
        -- player ranking. Rows are transient: rebuilt from each player's
        -- per-spell damage-taken breakdown on every refresh.
        local rows, byId = {}, {}
        for _, actor in pairs(segment.actors) do
            if not actor.isEnemy and actor.damageTakenSpells then
                for spellId, e in pairs(actor.damageTakenSpells) do
                    local v = tonumber(tostring(e.damage or 0)) or 0
                    if v > 0 then
                        local row = byId[spellId]
                        if not row then
                            row = { guid = "dts:" .. tostring(spellId), name = e.name,
                                    icon = e.icon, class = "ENEMY", isEnemy = true,
                                    isSpellRow = true, damage = 0 }
                            byId[spellId] = row
                            rows[#rows + 1] = row
                        end
                        row.damage = row.damage + v
                    end
                end
            end
        end
        table.sort(rows, function(a, b) return safeGT(a.damage or 0, b.damage or 0) end)
        return rows
    elseif mode == C.DISPLAY_MODE.ENEMY_HEALING then
        sortKey = "enemyHealingDone"
    elseif mode == C.DISPLAY_MODE.OTHER_RESOURCES then
        sortKey = "otherResourceGain"
    elseif mode == C.DISPLAY_MODE.ALTERNATE_POWER then
        sortKey = "alternatePowerGain"
    elseif mode == C.DISPLAY_MODE.DEFENSIVE_COOLDOWNS then
        sortKey = "defensiveCooldowns"
    elseif C.RESOURCE_MODE_POWER and C.RESOURCE_MODE_POWER[mode] then
        -- Per-power-type resource mode: rank by that type's accumulator
        local pt = C.RESOURCE_MODE_POWER[mode]
        local actors = {}
        for _, actor in pairs(segment.actors) do
            if not actor.isEnemy then
                local v = actor.resourceByType and actor.resourceByType[pt]
                if safeGT0(v) then table.insert(actors, actor) end
            end
        end
        table.sort(actors, function(a, b)
            local av = (a.resourceByType and a.resourceByType[pt]) or 0
            local bv = (b.resourceByType and b.resourceByType[pt]) or 0
            return safeGT(av, bv)
        end)
        return actors
    else
        sortKey = "damage"
    end

    -- Deaths: one row per DEATH, ordered first to last — not one row per
    -- player with a x2/x3 counter. With a counter you cannot tell what killed
    -- someone the first time versus the second, or where in the fight it
    -- happened. The reference meter lists deaths individually and puts the
    -- time of death on the row; this mirrors that.
    if mode == C.DISPLAY_MODE.DEATHS then
        local rows = {}
        local base = segment.startTimeWall
        for guid, actor in pairs(segment.actors) do
            local dlog = actor.deathLog
            if dlog then
                for _, entry in ipairs(dlog) do
                    local ts = tonumber(tostring(entry.timestamp or 0)) or 0
                    rows[#rows + 1] = {
                        name        = actor.name,
                        class       = actor.class,
                        guid        = guid,
                        isDeathRow  = true,
                        deaths      = 1,      -- every row is exactly one death
                        _death      = entry,  -- recap source for the tooltip
                        _deathAt    = (base and ts > 0) and (ts - base) or nil,
                        _deathTs    = ts,
                    }
                end
            end
        end
        -- Chronological. Rows without a usable timestamp keep their order at
        -- the end rather than being dropped.
        table.sort(rows, function(a, b)
            return (a._deathTs or math.huge) < (b._deathTs or math.huge)
        end)
        for i, row in ipairs(rows) do row._deathIndex = i end
        return rows
    end

    local actors = {}
    -- Modes that rank enemy NPCs instead of group members
    local enemyMode = (mode == C.DISPLAY_MODE.ENEMY_DAMAGE_TAKEN
        or mode == C.DISPLAY_MODE.ENEMY_HEALING)
    -- Frags rank the name-keyed kill-tally entries
    local fragMode = (mode == C.DISPLAY_MODE.KILLING_BLOWS)
    -- Auras & Void Zones ranks the per-debuff entries
    local debuffMode = (mode == C.DISPLAY_MODE.VOIDZONE_DAMAGE)
    for guid, actor in pairs(segment.actors) do
        if fragMode then
            if actor.isFrag and safeGT0(actor[sortKey]) then
                table.insert(actors, actor)
            end
        elseif debuffMode then
            -- Listed on damage OR uptime: a pure control debuff does no damage
            -- but still belongs in this view.
            if actor.isBossDebuff
               and (safeGT0(actor.damage) or safeGT0(actor.debuffUptime)) then
                table.insert(actors, actor)
            end
        elseif enemyMode then
            -- Enemy modes: real enemy NPCs only, never the synthetic entries
            if actor.isEnemy and not actor.isFrag and not actor.isBossDebuff
               and safeGT0(actor[sortKey]) then
                table.insert(actors, actor)
            end
        elseif not actor.isEnemy and safeGT0(actor[sortKey]) then
            table.insert(actors, actor)
        end
    end

    table.sort(actors, function(a, b)
        return safeGT(a[sortKey] or 0, b[sortKey] or 0)
    end)

    return actors
end

-- Get segment duration (only actual combat time)
function DB:GetSegmentDuration(segment)
    if not segment then return 0 end

    -- Wash through tonumber to strip SecretValue taint (PvP arenas)
    local total = tonumber(tostring(segment.duration or 0)) or 0

    -- A finished fight has a final duration. The reference meter behaves the
    -- same way: it locks every actor's timer at combat end and its
    -- GetCombatTime returns end_time - start_time, which nothing can extend
    -- afterwards. Without this, a stray combatStartTime left on a closed
    -- segment keeps inflating the divisor and everyone's DPS drifts downward
    -- after the kill.
    --
    -- Deliberately only bIsClosed, not endTime: endTime is stamped at every
    -- combat end, including trash that later resumes in the same segment, and
    -- freezing on it would stop that fight's clock mid-pull. Restored fights
    -- need no check at all — they carry no combatStartTime, so the branch
    -- below is skipped anyway.
    if segment.bIsClosed then
        return total
    end

    -- Add current combat session time if in combat
    if segment.combatStartTime then
        local start = tonumber(tostring(segment.combatStartTime)) or 0
        if start > 0 then
            total = total + (GetTime() - start)
        end
    end

    return total
end

-- Reset all data (clears BOTH current AND overall - user triggered)
function DB:Reset()
    self.Data.segments = {}
    self.Data.overallSegment = DB.CreateSegment(C.SEGMENT_TYPE.OVERALL, "Overall")
    self:NewSegment()

    if EDM.UI then
        -- A window still set to one of the fights just thrown away would show
        -- "No data in this segment" for good: back to the current fight.
        for _, inst in pairs(EDM.UI.instances or {}) do
            if inst.segmentIndex and inst.segmentIndex > 0 and inst.SetSegment then
                pcall(inst.SetSegment, inst, 0)
            end
        end
        EDM.UI:Refresh()
    end
end

-- Start new current segment (clears current only, keeps overall - combat triggered)
function DB:StartNewCurrentSegment()
    -- The outgoing fight is done with its scratch buffers. Trash pulls never
    -- reach EndSegment (no ENCOUNTER_END), so without this they keep a full
    -- event buffer per actor for as long as they stay in the segment list —
    -- and a raid night is mostly trash pulls.
    self:ReleaseRuntimeState(self.Data.currentSegment)

    -- Create fresh current segment
    local segment = DB.CreateSegment(C.SEGMENT_TYPE.CURRENT, "Current Combat")

    -- Get instance info
    local instance = Utils.GetInstanceInfo and Utils.GetInstanceInfo() or {}
    segment.instanceName = instance.name
    segment.instanceType = instance.type

    -- Set as current (don't touch overall)
    self.Data.currentSegment = segment

    -- Add to segment list
    table.insert(self.Data.segments, 1, segment)

    -- Trim old segments
    local maxSegments = (EDM.db and EDM.db.profile and EDM.db.profile.combat and EDM.db.profile.combat.maxSegments) or C.MAX_SEGMENTS
    while #self.Data.segments > maxSegments do
        table.remove(self.Data.segments)
    end

    return segment
end

-- Get segment by index (1 = current, 2 = previous, etc.)
function DB:GetSegment(index)
    if index == 0 then
        return self.Data.overallSegment
    else
        return self.Data.segments[index]
    end
end

-- Segment persistence (SavedVariables)
-- Serialize a segment into a lightweight table, stripping runtime-only fields.
local function SerializeSegment(seg)
    if not seg then return nil end

    local actors = {}
    for guid, actor in pairs(seg.actors or {}) do
        actors[guid] = {
            guid = actor.guid,
            name = actor.name,
            class = actor.class,
            damage = actor.damage or 0,
            healing = actor.healing or 0,
            absorbs = actor.absorbs or 0,
            overhealing = actor.overhealing or 0,
            damageTaken = actor.damageTaken or 0,
            healingTaken = actor.healingTaken or 0,
            deaths = actor.deaths or 0,
            interrupts = actor.interrupts or 0,
            dispels = actor.dispels or 0,
            ccBreaks = actor.ccBreaks or 0,
            resurrects = actor.resurrects or 0,
            friendlyFire = actor.friendlyFire or 0,
            activeTime = actor.activeTime or 0,
            activeTimeHeal = actor.activeTimeHeal or 0,
            healDenied = actor.healDenied or 0,
            resourceByType = actor.resourceByType,
            killCount = actor.killCount or 0,
            isFrag = actor.isFrag,
            buffUptime = actor.buffUptime or 0,
            debuffUptime = actor.debuffUptime or 0,
            isBossDebuff = actor.isBossDebuff,
            enemyHealingDone = actor.enemyHealingDone or 0,
            otherResourceGain = actor.otherResourceGain or 0,
            alternatePowerGain = actor.alternatePowerGain or 0,
            defensiveCooldowns = actor.defensiveCooldowns or 0,
            isEnemy = actor.isEnemy,
        }
    end

    return {
        name = seg.name,
        type = seg.type,
        enemy = seg.enemy,
        bossName = seg.bossName,
        bossId = seg.bossId,
        difficultyId = seg.difficultyId,
        success = seg.success,
        instanceName = seg.instanceName,
        instanceType = seg.instanceType,
        startTime = seg.startTime,
        endTime = seg.endTime,
        duration = seg.duration or 0,
        totalDamage = seg.totalDamage or 0,
        totalHealing = seg.totalHealing or 0,
        totalAbsorbs = seg.totalAbsorbs or 0,
        actors = actors,
        savedAt = time(), -- real-world timestamp for age pruning
    }
end

-- Deserialize a saved segment back into a full segment structure.
local function DeserializeSegment(saved)
    if not saved then return nil end

    local seg = DB.CreateSegment(saved.type or C.SEGMENT_TYPE.CURRENT, saved.name or "Saved")
    seg.enemy = saved.enemy
    seg.bossName = saved.bossName
    seg.bossId = saved.bossId
    seg.difficultyId = saved.difficultyId
    seg.success = saved.success
    seg.instanceName = saved.instanceName
    seg.instanceType = saved.instanceType
    seg.startTime = saved.startTime
    seg.endTime = saved.endTime
    seg.duration = saved.duration or 0
    seg.totalDamage = saved.totalDamage or 0
    seg.totalHealing = saved.totalHealing or 0
    seg.totalAbsorbs = saved.totalAbsorbs or 0
    seg.savedAt = saved.savedAt
    seg.inCombat = false

    -- Restore actors
    for guid, actorData in pairs(saved.actors or {}) do
        local actor = DB.CreateActorData(actorData.guid, actorData.name, actorData.class)
        actor.damage = actorData.damage or 0
        actor.healing = actorData.healing or 0
        actor.absorbs = actorData.absorbs or 0
        actor.overhealing = actorData.overhealing or 0
        actor.damageTaken = actorData.damageTaken or 0
        actor.healingTaken = actorData.healingTaken or 0
        actor.deaths = actorData.deaths or 0
        actor.interrupts = actorData.interrupts or 0
        actor.dispels = actorData.dispels or 0
        actor.ccBreaks = actorData.ccBreaks or 0
        actor.resurrects = actorData.resurrects or 0
        actor.friendlyFire = actorData.friendlyFire or 0
        actor.activeTime = actorData.activeTime or 0
        actor.activeTimeHeal = actorData.activeTimeHeal or 0
        actor.healDenied = actorData.healDenied or 0
        if type(actorData.resourceByType) == "table" then
            for k, v in pairs(actorData.resourceByType) do
                actor.resourceByType[k] = v
            end
        end
        actor.killCount = actorData.killCount or 0
        actor.isFrag = actorData.isFrag
        actor.buffUptime = actorData.buffUptime or 0
        actor.debuffUptime = actorData.debuffUptime or 0
        actor.isBossDebuff = actorData.isBossDebuff
        actor.enemyHealingDone = actorData.enemyHealingDone or 0
        actor.otherResourceGain = actorData.otherResourceGain or 0
        actor.alternatePowerGain = actorData.alternatePowerGain or 0
        actor.defensiveCooldowns = actorData.defensiveCooldowns or 0
        actor.isEnemy = actorData.isEnemy
        seg.actors[guid] = actor
    end

    return seg
end

-- Is cross-session persistence enabled? (combat.persistData, default on)
local function PersistEnabled()
    local c = EDM.db and EDM.db.profile and EDM.db.profile.combat
    return not (c and c.persistData == false)
end

-- Save fight history to SavedVariables.
-- By default skips the live current segment (saved once a newer one supersedes
-- it). Pass includeCurrent=true (logout/reload) to persist everything that's
-- on screen, so the player keeps the latest fight too.
function DB:SaveSegments(includeCurrent)
    if not PersistEnabled() then return end
    local sv = _G["EpicDamageMeterDB"]
    if not sv then return end

    local maxSegments = (EDM.db and EDM.db.profile and EDM.db.profile.combat and EDM.db.profile.combat.maxSegments) or C.MAX_SEGMENTS
    local saved = {}

    for i, seg in ipairs(self.Data.segments) do
        -- Skip the current active segment unless we're doing a full save
        -- (logout/reload) or it has already ended.
        if includeCurrent or seg ~= self.Data.currentSegment or seg.endTime then
            local serialized = SerializeSegment(seg)
            if serialized then
                saved[#saved + 1] = serialized
            end
        end
        if #saved >= maxSegments then break end
    end

    sv.fightHistory = saved
    Utils.Debug("Saved " .. #saved .. " segments to SavedVariables")
end

-- Load fight history from SavedVariables.
-- Called on login/reload to restore past fights.
function DB:LoadSegments()
    if not PersistEnabled() then return 0 end
    local sv = _G["EpicDamageMeterDB"]
    if not sv or not sv.fightHistory then return 0 end

    local maxSegments = (EDM.db and EDM.db.profile and EDM.db.profile.combat and EDM.db.profile.combat.maxSegments) or C.MAX_SEGMENTS
    local loaded = 0

    -- Prune old fights (older than 7 days)
    local maxAge = 7 * 24 * 60 * 60
    local now = time()

    for _, saved in ipairs(sv.fightHistory) do
        if loaded >= maxSegments then break end

        -- Skip segments older than 7 days
        if saved.savedAt and (now - saved.savedAt) > maxAge then
            -- skip old segment
        else
            local seg = DeserializeSegment(saved)
            if seg then
                table.insert(self.Data.segments, seg)
                loaded = loaded + 1
            end
        end
    end

    Utils.Debug("Loaded " .. loaded .. " segments from SavedVariables")
    return loaded
end

-- Check if a segment is too short and should be discarded.
-- Returns true if the segment was discarded.
function DB:DiscardIfTooShort(segment)
    if not segment then return false end

    local minTime = (EDM.db and EDM.db.profile and EDM.db.profile.combat and EDM.db.profile.combat.minCombatTime) or 3
    local duration = segment.duration or 0

    -- Don't discard boss fights regardless of duration
    if segment.bossName or segment.type == C.SEGMENT_TYPE.BOSS then
        return false
    end

    -- Don't discard fights with significant damage
    if (segment.totalDamage or 0) > 0 and duration >= minTime then
        return false
    end

    if duration < minTime then
        -- Remove this segment from the list
        for i, seg in ipairs(self.Data.segments) do
            if seg == segment then
                table.remove(self.Data.segments, i)
                Utils.Debug("Discarded short segment: " .. (segment.enemy or segment.name or "Unknown") .. " (" .. string.format("%.1f", duration) .. "s)")
                return true
            end
        end
    end

    return false
end

-- Get a display label for a segment (used in menus and UI).
function DB:GetSegmentLabel(seg, index)
    if not seg then return "Unknown" end

    local label = seg.enemy or seg.bossName or seg.name or "Unknown"

    -- Internal working titles must never leak into the UI — show a neutral
    -- localized "Fight" instead. Secret strings (PvP arena enemy names on
    -- Retail) cannot be compared — leave them untouched, they still render.
    if not (issecretvalue and issecretvalue(label))
       and (label == "Current Combat" or label == "Saved" or label == "Current" or label == "Unknown") then
        local Lt = _G.EpicDamageMeter_Locale
        label = (Lt and Lt["Fight"]) or "Fight"
    end

    -- Add kill/wipe indicator for boss fights
    if seg.bossName or seg.type == C.SEGMENT_TYPE.BOSS then
        if seg.success == true then
            label = label .. " |cff00ff00(Kill)|r"
        elseif seg.success == false then
            label = label .. " |cffff0000(Wipe)|r"
        end
    end

    -- Fight duration so segments are distinguishable at a glance
    local dur = tonumber(tostring(seg.duration or 0)) or 0
    if dur > 0 and Utils and Utils.FormatTime then
        label = label .. " |cff8890a0" .. Utils.FormatTime(dur) .. "|r"
    end

    return label
end
