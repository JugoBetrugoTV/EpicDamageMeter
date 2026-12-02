--[[
    EpicDamageMeter – Core (Classic)
    Addon lifecycle: init, CLEU hookup, combat events, visibility.
    Runs on Classic Era, TBC, Wrath, Cata, MoP — guarded by isRetail check.
]]

local ADDON_NAME, EDM = ...
if EDM.useMeterAPI then return end  -- this core reads the combat log; not every 1.x client has one
local AceAddon = LibStub("AceAddon-3.0")
local AceEvent = LibStub("AceEvent-3.0")
local AceDB = LibStub("AceDB-3.0")
local AceTimer = LibStub("AceTimer-3.0")
local AceConsole = LibStub("AceConsole-3.0")
local LDB = LibStub("LibDataBroker-1.1")
local LDBIcon = LibStub("LibDBIcon-1.0")
local LSM = LibStub("LibSharedMedia-3.0")

-- Create main addon object
local Core = AceAddon:NewAddon(ADDON_NAME, "AceEvent-3.0", "AceTimer-3.0", "AceConsole-3.0")
-- Broadcaster Tools > "Suppress Alerts": silences the addon's own chat
-- messages. The switch was saved and nothing ever read it.
do
    local origPrint = Core.Print or AceConsole.Print
    function Core:Print(...)
        local p = self.db and self.db.profile
        if p and p.broadcaster and p.broadcaster.suppressAlerts then return end
        return origPrint(self, ...)
    end
end
EDM.Core = Core

-- Local references
local C = EDM.Constants
local Utils = EDM.Utils
local DB = EDM.Database

-- Localization
local L = EpicDamageMeter_Locale or {}

-- Addon state
Core.initialized = false
Core.inCombat = false
Core.combatStartTime = nil
Core.updateTimer = nil
Core.graphTimer = nil

-- Data Broker object for minimap icon
local dataBroker = LDB:NewDataObject(ADDON_NAME, {
    type = "data source",
    text = C.ADDON_SHORT,
    icon = "Interface\\AddOns\\EpicDamageMeter\\Textures\\logo_64", -- the addon's app icon
    OnClick = function(self, button)
        if button == "LeftButton" then
            if IsShiftKeyDown() then
                Core:ToggleLock()
            else
                Core:ToggleWindow()
            end
        elseif button == "RightButton" then
            Core:OpenConfig()
        elseif button == "MiddleButton" then
            Core:Reset()
        end
    end,
    OnTooltipShow = function(tooltip)
        tooltip:AddLine(C.Wordmark())
        tooltip:AddLine(" ")
        tooltip:AddLine("|cffffffffLeft-Click:|r Toggle Window", 0.8, 0.8, 0.8)
        tooltip:AddLine("|cffffffffShift+Left-Click:|r Lock/Unlock", 0.8, 0.8, 0.8)
        tooltip:AddLine("|cffffffffRight-Click:|r Options", 0.8, 0.8, 0.8)
        tooltip:AddLine("|cffffffffMiddle-Click:|r Reset Data", 0.8, 0.8, 0.8)
    end,
})

-- Addon initialization
function Core:OnInitialize()
    -- Initialize database
    self.db = AceDB:New("EpicDamageMeterDB", C.DEFAULT_SETTINGS, true)
    EDM.db = self.db

    -- Apply the saved language preference now that the DB is ready.
    -- _Apply.lua ran at file-parse time when self.db didn't exist yet,
    -- so it could only fall back to the client locale. Re-run with the
    -- actual saved choice — this rewrites EpicDamageMeter_Locale in-place
    -- so every `local L = EpicDamageMeter_Locale` reference picks it up.
    if _G.EpicDamageMeter_ApplyLocale then
        local code = self.db.profile.language
        if not code or code == "auto" then code = GetLocale and GetLocale() or "enUS" end
        _G.EpicDamageMeter_ApplyLocale(code)
    end

    -- Setup profile callbacks
    self.db.RegisterCallback(self, "OnProfileChanged", "OnProfileChanged")
    self.db.RegisterCallback(self, "OnProfileCopied", "OnProfileChanged")
    self.db.RegisterCallback(self, "OnProfileReset", "OnProfileChanged")

    -- Initialize database structures
    DB:Initialize()

    -- Register minimap icon
    LDBIcon:Register(ADDON_NAME, dataBroker, self.db.profile.minimap)
    pcall(Utils.StyleMinimapButton, ADDON_NAME)

    -- Register slash commands (AceConsole method)
    self:RegisterChatCommand("edm", "SlashCommand")
    self:RegisterChatCommand("epicdm", "SlashCommand")
    self:RegisterChatCommand("epicdamagemeter", "SlashCommand")

    -- Fallback: Direct slash command registration (in case AceConsole fails)
    SLASH_EPICDAMAGEMETER1 = "/edm"
    SLASH_EPICDAMAGEMETER2 = "/epicdm"
    SlashCmdList["EPICDAMAGEMETER"] = function(msg)
        Core:SlashCommand(msg)
    end

    Utils.Debug("Core initialized")
end

-- Addon enable
function Core:OnEnable()
    -- Register events
    self:RegisterEvents()

    -- Create UI
    if EDM.UI then
        EDM.UI:Initialize()

        -- See UI:RestoreAllGeometry -- the geometry read during Initialize is
        -- not reliable on every client, so it is applied again here.
        if EDM.UI.RestoreAllGeometry then
            pcall(EDM.UI.RestoreAllGeometry, EDM.UI)
            C_Timer.After(0.5, function()
                pcall(EDM.UI.RestoreAllGeometry, EDM.UI)
            end)
        end

        -- "Start hidden" option: keep windows hidden on login so the player
        -- reveals them only via their configured key binding.
        if self.db and self.db.profile and self.db.profile.startHidden then
            self:HideWindow()
        end
    end

    -- Start update timer
    self:StartUpdateTimer()

    -- Print load message
    self:Print(L["ADDON_LOADED"] or "EpicDamageMeter loaded. Type /edm config for settings, /edm help for all commands.")

    self.initialized = true
    Utils.Debug("Core enabled")
end

-- Addon disable
function Core:OnDisable()
    self:UnregisterAllEvents()
    self:CancelAllTimers()

    Utils.Debug("Core disabled")
end

-- Profile changed callback
function Core:OnProfileChanged()
    -- Update minimap icon
    LDBIcon:Refresh(ADDON_NAME, self.db.profile.minimap)

    -- Update UI
    if EDM.UI then
        EDM.UI:ApplySettings()
        EDM.UI:Refresh()
    end

    Utils.Debug("Profile changed")
end

-- Safe event registration with error logging
local function SafeRegisterEvent(self, event, callback)
    local ok, err = pcall(self.RegisterEvent, self, event, callback)
    if not ok then
        Utils.Debug("Failed to register event " .. event .. ": " .. tostring(err))
    end
end

-- Register all events
function Core:RegisterEvents()
    -- Combat events
    SafeRegisterEvent(self, "PLAYER_REGEN_DISABLED", "OnCombatStart")
    SafeRegisterEvent(self, "PLAYER_REGEN_ENABLED", "OnCombatEnd")

    -- Combat log
    SafeRegisterEvent(self, "COMBAT_LOG_EVENT_UNFILTERED", "OnCombatLogEvent")

    -- Encounter events
    SafeRegisterEvent(self, "ENCOUNTER_START", "OnEncounterStart")
    SafeRegisterEvent(self, "ENCOUNTER_END", "OnEncounterEnd")

    -- Zone events
    SafeRegisterEvent(self, "ZONE_CHANGED_NEW_AREA", "OnZoneChanged")
    SafeRegisterEvent(self, "PLAYER_ENTERING_WORLD", "OnPlayerEnteringWorld")

    -- Persist fight history right before SavedVariables flush (reload/logout)
    SafeRegisterEvent(self, "PLAYER_LOGOUT", "OnLogout")

    -- Group events
    SafeRegisterEvent(self, "GROUP_ROSTER_UPDATE", "OnGroupRosterUpdate")

    -- Pet events
    SafeRegisterEvent(self, "UNIT_PET", "OnUnitPet")

    -- Threat events
    SafeRegisterEvent(self, "UNIT_THREAT_LIST_UPDATE", "OnThreatUpdate")
    SafeRegisterEvent(self, "PLAYER_TARGET_CHANGED", "OnThreatUpdate")

    Utils.Debug("Events registered")
end

-- Start update timer using OnUpdate (more reliable than AceTimer)
function Core:StartUpdateTimer()
    -- Cancel any existing timer
    if self.updateTimer then
        self:CancelTimer(self.updateTimer)
        self.updateTimer = nil
    end

    -- Create update frame if it doesn't exist
    if not self.updateFrame then
        self.updateFrame = CreateFrame("Frame")
        self.updateFrame.elapsed = 0
        local int = self.db.profile.display.refreshRate or C.UPDATE_INTERVAL
        if int < 0.5 then int = 0.5 end
        self.updateFrame.interval = int
        self.updateFrame:SetScript("OnUpdate", function(frame, elapsed)
            frame.elapsed = frame.elapsed + elapsed
            if frame.elapsed >= frame.interval then
                frame.elapsed = 0
                Core:OnUpdateTimer()
            end
        end)
    end

    local int = self.db.profile.display.refreshRate or C.UPDATE_INTERVAL
    if int < 0.5 then int = 0.5 end
    -- Broadcaster Tools > "60 Updates per Second": every frame.
    local bc = self.db.profile.broadcaster
    if bc and bc.sixtyUpdatesPerSec then int = 1 / 60 end
    self.updateFrame.interval = int
    self.updateFrame:Show()

    Utils.Debug("Update timer started with interval:", self.updateFrame.interval)
end

-- Update timer callback
function Core:OnUpdateTimer()
    if not self.initialized then return end

    -- Update all UI instances (multi-window support)
    if EDM.UI then
        for id, instance in pairs(EDM.UI.instances) do
            -- A hidden window (faded out of combat, closed, minimized) has no
            -- one looking at it; the Retail path already skips them. It redraws
            -- on the first tick after it is shown again. One window throwing
            -- must not take the others down with it, nor go unrecorded.
            if instance and instance.frame and instance.frame:IsShown() then
                local ok, err = pcall(instance.UpdateBars, instance)
                if not ok then
                    Utils.LogError("UI", "UpdateBars[" .. tostring(id) .. "]: " .. tostring(err))
                end
            end
        end
    end

    -- Update graph (always collect data, draws only when visible)
    if EDM.Graph then
        EDM.Graph:Update()
    end

    -- Update detail window if visible (throttled to reduce CPU)
    if EDM.DetailWindow and EDM.DetailWindow.frame and EDM.DetailWindow.frame:IsShown() then
        local now = GetTime()
        local detailInterval = C.DETAIL_UPDATE_INTERVAL or 1.0
        if not self.lastDetailUpdate or (now - self.lastDetailUpdate) >= detailInterval then
            self.lastDetailUpdate = now
            Utils.SafeCall(EDM.DetailWindow.Update, EDM.DetailWindow)
        end
    end
end

-- Combat start
function Core:OnCombatStart()
    -- Re-engaged before the deferred combat-end fired? Cancel it and treat this
    -- as a CONTINUATION of the same fight (no new segment, no timer resets).
    if self._combatEndTimer then
        self:CancelTimer(self._combatEndTimer)
        self._combatEndTimer = nil
    end
    self._combatEndDeadline = nil

    local wasInCombat = self.inCombat
    self.inCombat = true
    -- Only stamp a fresh session start on a genuinely new combat (not a resume).
    if not wasInCombat then self.combatStartTime = GetTime() end

    -- Cancel any pending segment timeout
    if self.segmentTimeoutTimer then
        self:CancelTimer(self.segmentTimeoutTimer)
        self.segmentTimeoutTimer = nil
    end

    -- Check if we should start a new segment on this combat
    local combatCfg = self.db and self.db.profile and self.db.profile.combat
    local resetPerCombat = combatCfg and combatCfg.resetOnCombat
    local combatTimeout = combatCfg and combatCfg.combatTimeout or 3
    local segment = DB.Data.currentSegment

    -- Never start a new segment when this is a continuation (we never left
    -- combat), nor while a boss encounter is flagged in progress.
    if not wasInCombat and (resetPerCombat or not segment) and not self.encounterInProgress then
        -- Check if enough time has passed since last combat (avoid micro-resets from multi-phase fights)
        local timeSinceLastCombat = segment and segment.lastCombatEnd and (GetTime() - segment.lastCombatEnd) or 999
        if timeSinceLastCombat > combatTimeout or not segment then
            DB:StartNewCurrentSegment()
            segment = DB.Data.currentSegment
            Utils.Debug("Combat started - New current segment (gap: " .. string.format("%.1f", timeSinceLastCombat) .. "s)")
        end
    end

    -- Update window visibility (auto-show, fade restore, etc.)
    self:UpdateVisibility(true)

    if segment then
        segment.inCombat = true
        -- Mark when this combat session started (for duration tracking). On a
        -- continuation, keep the original start so the timer stays continuous.
        --
        -- Never on a segment that already ended, and never from the stale
        -- self.combatStartTime: after ENCOUNTER_END closes the segment, combat
        -- often re-engages on leftover adds. Stamping the ORIGINAL pull time
        -- here made the next FinalizeCombatEnd add the whole fight a second
        -- time, doubling the duration and halving everyone's DPS the instant
        -- the boss died.
        if not segment.bIsClosed and not segment.combatStartTime then
            segment.combatStartTime = GetTime()
        end
        -- Set overall start time if not set yet
        if not segment.startTime then
            segment.startTime = self.combatStartTime
        end
        -- Wall-clock twin of startTime, so combat-log timestamps (which use a
        -- different base) can be turned into "x into the fight".
        if not segment.startTimeWall then
            segment.startTimeWall = time()
        end
        -- Track enemy/target name for segment label
        if not segment.enemy or segment.enemy == "" then
            local targetName = UnitName("target")
            if targetName and UnitCanAttack("player", "target") then
                segment.enemy = targetName
            end
        end

        -- Open the buff clock for self-buffs already active at pull —
        -- without this snapshot, pre-pull buffs would read 0% uptime.
        if not wasInCombat and EDM.Parser and EDM.Parser.ScanGroupBuffs then
            pcall(EDM.Parser.ScanGroupBuffs, EDM.Parser, segment)
        end
    end

    Utils.Debug("Combat started")
end

-- Is any OTHER group member still in combat? Used to decide whether a fight is
-- really over: a boss lingering at 0% during RP, or a phase transition, keeps
-- the group in combat even when WE briefly drop it.
function Core:IsGroupInCombat()
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            if UnitAffectingCombat("raid" .. i) then return true end
        end
    elseif IsInGroup() then
        for i = 1, GetNumGroupMembers() - 1 do
            if UnitAffectingCombat("party" .. i) then return true end
        end
    end
    return false
end

-- Combat end (PLAYER_REGEN_ENABLED). Instead of closing the segment right away,
-- defer and only finalize once the WHOLE group is out of combat. This keeps a
-- fight in one segment across brief combat drops (RP at 0%, line-of-sight,
-- phase changes) WITHOUT relying on ENCOUNTER events — so it also covers
-- Classic/SoD dungeon bosses that fire none.
function Core:OnCombatEnd()
    if not self.inCombat then return end

    -- Solo: nothing else to wait on, finalize now.
    if not IsInGroup() and not IsInRaid() then
        self:FinalizeCombatEnd()
        return
    end

    -- In a group: defer and re-check the group's combat state. A hard deadline
    -- caps how long we wait, so a bugged "stuck in combat" group member can't
    -- keep the segment open forever.
    if not self._combatEndTimer then
        self._combatEndDeadline = GetTime() + 20
    end
    if self._combatEndTimer then self:CancelTimer(self._combatEndTimer) end
    self._combatEndTimer = self:ScheduleTimer("CheckCombatEnd", 1.2)
end

-- Deferred check: finalize only when neither we nor the group are in combat.
function Core:CheckCombatEnd()
    self._combatEndTimer = nil
    if not self.inCombat then return end
    -- Still personally in combat? OnCombatStart will have re-armed us, or a
    -- fresh PLAYER_REGEN_ENABLED will. Nothing to do.
    if UnitAffectingCombat("player") then return end
    -- A groupmate is still fighting (boss alive at 0%, adds, phase): wait —
    -- unless we've blown past the safety deadline.
    if self:IsGroupInCombat() and GetTime() < (self._combatEndDeadline or 0) then
        self._combatEndTimer = self:ScheduleTimer("CheckCombatEnd", 1.2)
        return
    end
    self:FinalizeCombatEnd()
end

-- Actually close out the current combat session.
function Core:FinalizeCombatEnd()
    if not self.inCombat then return end
    self.inCombat = false
    self.combatStartTime = nil
    self._combatEndDeadline = nil
    if self._combatEndTimer then self:CancelTimer(self._combatEndTimer); self._combatEndTimer = nil end

    local segment = DB.Data.currentSegment
    if segment then
        segment.inCombat = false
        -- Accumulate this combat session's time into duration. Only while the
        -- segment is still open: EndSegment (ENCOUNTER_END) already finalized
        -- the duration of a killed boss, and adding to it here would count the
        -- post-kill mop-up on top of a number that is supposed to be final.
        -- Trash pulls never reach EndSegment, stay unclosed, and accumulate
        -- here as before.
        if segment.combatStartTime and not segment.bIsClosed then
            segment.duration = (segment.duration or 0) + (GetTime() - segment.combatStartTime)
        end
        segment.combatStartTime = nil -- Stop the timer either way
        segment.lastCombatEnd = GetTime()
    end

    -- Invalidate bar dirty-check state so UI re-renders fully
    if EDM.UI then
        for _, inst in pairs(EDM.UI.instances) do
            if inst.InvalidateBarCache then
                inst:InvalidateBarCache()
            end
        end
        -- Update UI (data stays visible after combat)
        EDM.UI:Refresh()
    end

    -- Update window visibility (auto-hide, fade, etc.)
    self:UpdateVisibility(false)

    -- Persist fight history so a mid-raid reload keeps completed fights.
    if DB.SaveSegments then DB:SaveSegments() end

    -- Printed raw, this arrived in chat as "6.2139999999999". Two decimals
    -- is all the number is worth.
    Utils.Debug("Combat ended, total duration:",
        string.format("%.2fs", tonumber(segment and segment.duration) or 0))
end

-- Logout / reload: flush everything (including the current fight) to
-- SavedVariables so nothing on screen is lost across the reload.
-- Write every window's geometry before SavedVariables are flushed.
--
-- Until now geometry was only written when you finished dragging the frame or
-- the resize grip. Anything else that moved or resized a window -- snapping to
-- another window, the scale and size sliders, a profile switch, or simply a
-- window that had never been dragged in this session -- was never persisted,
-- so a reload rebuilt it from the profile defaults and it reappeared centred
-- at the default size. Saving here covers all of those at once, because this
-- runs on the way out no matter how the window got where it is.
local function saveAllWindowGeometry()
    local UI = EDM.UI
    if not (UI and UI.instances) then return end
    for _, inst in pairs(UI.instances) do
        if inst and inst.frame and inst.SavePosition then
            pcall(inst.SavePosition, inst)
        end
    end
end

-- Print the main window's current geometry as a block that can be pasted
-- into UserConfig.lua. Needed on clients that never restore saved variables:
-- there, a position can only be pinned in an addon file, and hand-copying
-- six numbers out of a diagnostic is how transcription errors happen.
function Core:PrintPinnableGeometry()
    local inst = EDM.UI and EDM.UI.instances and EDM.UI.instances[1]
    if not (inst and inst.frame) then
        self:Print(L["No window to read"] or "No window to read")
        return
    end
    local point, _, relPoint, x, y = inst.frame:GetPoint()
    local w, h = inst.frame:GetSize()
    self:Print("|cff00ff00UserConfig.lua|r - paste over the window entry:")
    print(string.format("    window = { point = %q, relPoint = %q,",
        tostring(point or "CENTER"), tostring(relPoint or point or "CENTER")))
    print(string.format("        x = %.1f, y = %.1f, width = %.0f, height = %.0f, scale = %.2f },",
        tonumber(x) or 0, tonumber(y) or 0, tonumber(w) or 300, tonumber(h) or 200,
        tonumber(inst.frame:GetScale()) or 1))
end

function Core:OnLogout()
    saveAllWindowGeometry()
    if EDM.db then
        EDM.db.global = EDM.db.global or {}
        EDM.db.global._savedAt = time()
    end
    if DB.SaveSegments then DB:SaveSegments(true) end
end

-- Check if group/instance changed (should reset overall)
function Core:CheckGroupChange()
    local currentInstance = Utils.GetInstanceInfo()
    local currentGroupType = self:GetGroupType()

    -- Check if we're in a new instance/group
    local shouldReset = false

    if self.lastInstanceName and self.lastInstanceName ~= currentInstance.name then
        -- Only reset when entering a dungeon/raid, not when leaving PvP back to the world
        local isPveInstance = currentInstance.type == "party" or currentInstance.type == "raid"
        if isPveInstance then
            shouldReset = true
            Utils.Debug("Instance changed from", self.lastInstanceName, "to", currentInstance.name)
        end
    end

    if self.lastGroupType and self.lastGroupType ~= currentGroupType then
        -- Reset when joining a new PvE group, not when leaving PvP.
        --
        -- The origin has to be checked too, which it was not. Walking out of
        -- an arena or battleground leaves you grouped in the open world, so
        -- the type goes arena -> party, which read as "joined a PvE group"
        -- and wiped everything the moment the arena closed.
        local leftPvP = (self.lastGroupType == "arena" or self.lastGroupType == "battleground")
        local joinedPveGroup = currentGroupType == "party" or currentGroupType == "raid"
        if joinedPveGroup and not leftPvP then
            shouldReset = true
            Utils.Debug("Group changed from", self.lastGroupType, "to", currentGroupType)
        end
    end

    -- Store current state
    self.lastInstanceName = currentInstance.name
    self.lastGroupType = currentGroupType

    if shouldReset then
        self:Print(L["New group/instance detected. Resetting data."] or "New group/instance detected. Resetting data.")
        DB:Reset()
    end
end

-- Get current group type
function Core:GetGroupType()
    if IsInRaid() then
        return "raid"
    elseif IsInGroup() then
        local instanceType = select(2, IsInInstance())
        if instanceType == "pvp" then
            return "battleground"
        elseif instanceType == "arena" then
            return "arena"
        else
            return "party"
        end
    end
    return "solo"
end

-- Encounter start
function Core:OnEncounterStart(event, encounterID, encounterName, difficultyID, groupSize)
    Utils.Debug("Encounter started:", encounterName, "Difficulty:", difficultyID)

    -- Mark the encounter as active so OnCombatStart won't split the fight into
    -- a new segment if combat briefly drops mid-encounter (e.g. a boss that
    -- lingers at 0% during RP, like Balnazzar / Lillian Voss).
    self.encounterInProgress = true

    -- Create a boss segment
    local bossInfo = {
        id = encounterID,
        name = encounterName,
        difficultyId = difficultyID,
        groupSize = groupSize,
    }

    DB:NewSegment(encounterName, C.SEGMENT_TYPE.BOSS, bossInfo)

    -- If we're already in combat (pulled into the encounter), seed the boss
    -- segment's combat timer so its duration tracks from the encounter start.
    local seg = DB.Data.currentSegment
    if seg and self.inCombat then
        seg.combatStartTime = GetTime()
        seg.startTime = seg.startTime or GetTime()
        seg.inCombat = true
    end
end

-- Encounter end
function Core:OnEncounterEnd(event, encounterID, encounterName, difficultyID, groupSize, success)
    Utils.Debug("Encounter ended:", encounterName, "Success:", success)

    self.encounterInProgress = false

    local won = (success == 1)

    local segment = DB.Data.currentSegment
    if segment then
        segment.success = won
        DB:EndSegment(won)
    end

    -- Kill or wipe gets its own cue, so the outcome is audible before you
    -- look at the screen.
    if EDM.Sounds and EDM.Sounds.EncounterEnd then
        pcall(EDM.Sounds.EncounterEnd, EDM.Sounds, won)
    end

    -- Persist completed fight history after each boss.
    if DB.SaveSegments then DB:SaveSegments() end

    -- Do NOT create a new empty segment here. Keep the just-killed boss fight
    -- on screen so the player can analyze it. The next pull's
    -- OnCombatStart starts a fresh segment automatically. Creating an empty
    -- segment here is what caused the blank "Waiting for combat" on MoP.
end

-- Zone changed
function Core:OnZoneChanged()
    local instance = Utils.GetInstanceInfo()
    Utils.Debug("Zone changed:", instance.name, "Type:", instance.type)

    -- Safety: a zone change means any encounter is over even if ENCOUNTER_END
    -- never fired (left the instance, disconnect, etc.). Clear the flag so
    -- segmentation can't get stuck on one fight forever.
    self.encounterInProgress = false

    -- Check if we should auto-reset for new instance
    C_Timer.After(1, function()
        self:CheckGroupChange()
        self:CheckVisibilityConditions()
    end)
end

-- Player entering world
function Core:OnPlayerEnteringWorld(event, isInitialLogin, isReloadingUi)
    if isInitialLogin or isReloadingUi then
        Utils.Debug("Player entering world")

        -- Restore saved fight history from the previous session/reload.
        -- DB:Initialize() already made an empty overall + current segment;
        -- discard those, load the saved fights, then start a fresh current.
        if DB.LoadSegments then
            DB.Data.overallSegment = DB.CreateSegment(C.SEGMENT_TYPE.OVERALL, "Overall")
            DB.Data.segments = {}
            DB.Data.currentSegment = nil
            local loaded = DB:LoadSegments() or 0
            DB:StartNewCurrentSegment()
            Utils.Debug("Loaded " .. loaded .. " saved segments from history")
        end

        -- Initialize tracking state
        local instance = Utils.GetInstanceInfo()
        self.lastInstanceName = instance.name
        self.lastGroupType = self:GetGroupType()

        -- Refresh UI. Re-apply settings on a short delay too: on Classic/SoD the
        -- font system isn't fully ready during early login, so the first
        -- ApplySettings (in UI:Initialize) can leave bar fonts at the default
        -- size instead of the user's setting (e.g. 16pt). Re-applying once
        -- things are ready makes the saved size stick without the user having to
        -- nudge a slider.
        if EDM.UI then
            C_Timer.After(0.5, function()
                if EDM.UI.ApplySettings then EDM.UI:ApplySettings() end
            end)
            C_Timer.After(1, function()
                EDM.UI:Refresh()
            end)
        end
    else
        -- Zone change (not login/reload)
        C_Timer.After(1, function()
            self:CheckGroupChange()
        end)
    end
end

-- Group roster update
function Core:OnGroupRosterUpdate()
    Utils.Debug("Group roster updated")

    -- Check for group changes
    C_Timer.After(0.5, function()
        self:CheckGroupChange()
        self:CheckVisibilityConditions()
    end)
end

-- Unit pet changed
function Core:OnUnitPet(event, unit)
    Utils.Debug("Pet changed for unit:", unit)
end

function Core:OnThreatUpdate()
    if not self.inCombat then return end
    if EDM.Modules and EDM.Modules.Threat then
        EDM.Modules.Threat:Update()
    end
end

-- Combat log event handler
function Core:OnCombatLogEvent(event)
    if not self.initialized then return end

    -- Parse the combat log event
    if EDM.Parser then
        EDM.Parser:OnCombatLogEvent()
    end
end

-- Slash command handler
function Core:SlashCommand(input)
    input = input and input:trim():lower() or ""

    if input == "" or input == "show" then
        self:ShowWindow()
    elseif input == "hide" then
        self:HideWindow()
    elseif input == "toggle" then
        self:ToggleWindow()
    elseif input == "reset" then
        self:Reset()
    elseif input == "config" or input == "options" then
        self:OpenConfig()
    elseif input == "title" then
        self.db.profile.window.showTitle = not self.db.profile.window.showTitle
        if EDM.UI then
            for _, instance in pairs(EDM.UI.instances) do
                if instance.titleBar then
                    instance.titleBar:SetShown(self.db.profile.window.showTitle)
                end
            end
        end
        self:Print(L["Title bar:"] or "Title bar:", self.db.profile.window.showTitle and (L["ON"] or "ON") or (L["OFF"] or "OFF"))
    elseif input == "lock" then
        self:ToggleLock()
    elseif input == "graph" then
        self:ToggleGraph()
    elseif input == "minimap" then
        self:ToggleMinimap()
    elseif input == "debug" then
        self.db.profile.advanced.debugMode = not self.db.profile.advanced.debugMode
        self:Print(L["Debug mode:"] or "Debug mode:", self.db.profile.advanced.debugMode and (L["ON"] or "ON") or (L["OFF"] or "OFF"))
        if self.db.profile.advanced.debugMode then
            self:Print("|cff888888Commands: /edm diag, /edm errors, /edm log [n] [cat], /edm console|r")
        end
    elseif input == "savepos" or input == "pinpos" then
        self:PrintPinnableGeometry()
    elseif input == "dm" or input == "damagemeter" then
        -- The Retail core has a real diagnostic here, because that client
        -- feeds the meter from Blizzard's C_DamageMeter API. This client does
        -- not have that API at all -- it reads the combat log directly -- so
        -- there is nothing to report. Saying so beats "unknown command",
        -- which is what this used to answer.
        self:Print(L["Only on Retail: this client uses the combat log"]
            or "Only on Retail: this client uses the combat log")
        self:Print("|cff888888/edm diag, /edm log|r")
    elseif input == "diag" or input == "diagnostic" then
        if EDM.Utils and EDM.Utils.PrintDiagnostic then
            EDM.Utils.PrintDiagnostic()
        else
            self:Print("Diagnostic not available.")
        end
    elseif input == "errors" then
        if EDM.Utils and EDM.Utils.PrintErrors then
            EDM.Utils.PrintErrors()
        else
            self:Print("Error log not available.")
        end
    elseif input:match("^log") then
        local rest = input:match("^log%s*(.*)$") or ""
        local count = tonumber(rest:match("(%d+)")) or 30
        local cat = rest:match("(%a+)$")
        if cat and tonumber(cat) then cat = nil end
        if EDM.Utils and EDM.Utils.PrintDebugLog then
            EDM.Utils.PrintDebugLog(count, cat)
        else
            self:Print("Debug log not available.")
        end
    elseif input == "console" then
        -- Open Settings panel on the Debug tab (embedded console)
        if EDM.Config and EDM.Config.ShowQuickPanel then
            local cfg = EDM.Config
            if not cfg.quickPanel then cfg:ShowQuickPanel()
            elseif not cfg.quickPanel:IsShown() then cfg:ShowQuickPanel() end
            local idx = cfg.FindTabIndex and cfg:FindTabIndex("BuildDebugTab")
            if idx then cfg:SelectTab(idx) end
        elseif EDM.DebugConsole then
            EDM.DebugConsole:Toggle()
        else
            self:Print("Debug console not available.")
        end
    elseif input == "report" or input:match("^report%s") then
        self:ReportToChat(input)
    elseif input == "newwindow" or input == "new" then
        self:CreateNewWindow()
    elseif input == "help" then
        self:PrintHelp()
    elseif EDM.Tools and EDM.Tools:Handle(input) then
        -- a tool's own command (check, tools, ...)
    else
        self:Print((L["Unknown command:"] or "Unknown command:") .. " " .. input)
        self:PrintHelp()
    end
end

-- Print help
function Core:PrintHelp()
    self:Print(L["Commands:"] or "Commands:")
    self:Print("  /edm - " .. (L["Show main window"] or "Show main window"))
    self:Print("  /edm show|hide|toggle - " .. (L["Show/hide main window"] or "Show/hide main window"))
    self:Print("  /edm reset - " .. (L["Reset all data"] or "Reset all data"))
    self:Print("  /edm config - " .. (L["Open configuration"] or "Open configuration"))
    self:Print("  /edm lock - " .. (L["Toggle window lock"] or "Toggle window lock"))
    self:Print("  /edm graph - " .. (L["Toggle graph window"] or "Toggle graph window"))
    self:Print("  /edm minimap - " .. (L["Toggle minimap icon"] or "Toggle minimap icon"))
    self:Print("  /edm new - " .. (L["Create new meter window"] or "Create new meter window"))
    self:Print("  /edm check - " .. (L["Group Check"] or "Group Check"))
    self:Print("  /edm tools - " .. (L["Tools"] or "Tools"))
    self:Print("  /edm report [channel] - " .. (L["Report to chat"] or "Report to chat"))
    self:Print("  /edm debug - " .. (L["Toggle debug mode"] or "Toggle debug mode"))
    self:Print("  /edm diag - " .. (L["Run diagnostic scan"] or "Run diagnostic scan"))
    self:Print("  /edm errors - " .. (L["Show recent errors"] or "Show recent errors"))
    self:Print("  /edm log [n] [cat] - " .. (L["Show debug log"] or "Show debug log"))
    self:Print("  /edm console - " .. (L["Toggle debug console"] or "Toggle debug console"))
    self:Print("  /edm help - " .. (L["Show this help"] or "Show this help"))
end

-- Create new window
function Core:CreateNewWindow()
    if EDM.UI then
        local instance = EDM.UI:CreateNewInstance()
        if instance then
            self:Print((L["Created new window #"] or "Created new window #") .. instance.id)
        end
    end
end

-- Report to chat with enhanced options
function Core:ReportToChat(input, instance)
    -- Parse channel and mode from input
    -- Format: /edm report [channel] [mode] [count]
    -- Examples: /edm report party damage 5
    --           /edm report raid healing
    --           /edm report guild own
    local channel = "SAY"
    local reportMode = "damage" -- damage, healing, own
    local reportCount = 5
    local whisperTarget = nil

    local args = input:match("^report%s*(.*)$")
    if args and args ~= "" then
        local parts = {}
        for part in args:gmatch("%S+") do
            table.insert(parts, part:lower())
        end

        -- Parse channel
        if parts[1] then
            local ch = parts[1]:upper()
            if ch == "PARTY" or ch == "P" then
                channel = "PARTY"
            elseif ch == "RAID" or ch == "R" then
                channel = "RAID"
            elseif ch == "GUILD" or ch == "G" then
                channel = "GUILD"
            elseif ch == "INSTANCE" or ch == "I" then
                channel = "INSTANCE_CHAT"
            elseif ch == "SAY" or ch == "S" then
                channel = "SAY"
            elseif ch == "YELL" or ch == "Y" then
                channel = "YELL"
            elseif ch:match("^W:") then
                channel = "WHISPER"
                whisperTarget = ch:match("^W:(.+)$")
            end
        end

        -- Parse mode
        if parts[2] then
            local mode = parts[2]
            if mode == "damage" or mode == "dps" or mode == "d" then
                reportMode = "damage"
            elseif mode == "healing" or mode == "hps" or mode == "h" then
                reportMode = "healing"
            elseif mode == "own" or mode == "self" or mode == "me" then
                reportMode = "own"
            end
        end

        -- Parse count
        if parts[3] then
            reportCount = tonumber(parts[3]) or 5
            reportCount = math.min(math.max(reportCount, 1), 15)
        end
    end

    -- Get segment data
    local segment = DB.Data.currentSegment
    if not segment then
        self:Print(L["No data to report"] or "No data to report")
        return
    end

    local duration = DB:GetSegmentDuration(segment)
    if duration == 0 then duration = 1 end

    -- Helper function to send message
    local sent = 0
    local function SendMsg(msg)
        sent = sent + 1
        Utils.SendChatLine(msg, channel, channel == "WHISPER" and whisperTarget or nil, sent)
    end

    -- Report own data
    if reportMode == "own" then
        local playerGuid = UnitGUID("player")
        local playerActor = segment.actors[playerGuid]

        if not playerActor then
            self:Print(L["No personal data to report"] or "No personal data to report")
            return
        end

        local dps = playerActor.damage / duration
        local hps = playerActor.healing / duration

        SendMsg(string.format("--- My Stats (%s) ---", Utils.FormatTime(duration)))
        SendMsg(string.format("Damage: %s (%s DPS) | Healing: %s (%s HPS)",
            Utils.FormatNumber(playerActor.damage),
            Utils.FormatNumber(dps),
            Utils.FormatNumber(playerActor.healing),
            Utils.FormatNumber(hps)
        ))

        -- Top abilities
        if playerActor.abilities and next(playerActor.abilities) then
            local sortedAbilities = {}
            for _, ability in pairs(playerActor.abilities) do
                if ability.damage > 0 then
                    table.insert(sortedAbilities, ability)
                end
            end
            table.sort(sortedAbilities, function(a, b) return a.damage > b.damage end)

            if #sortedAbilities > 0 then
                local topAbilities = {}
                for i = 1, math.min(3, #sortedAbilities) do
                    table.insert(topAbilities, string.format("%s: %s", sortedAbilities[i].name, Utils.FormatNumber(sortedAbilities[i].damage)))
                end
                SendMsg("Top: " .. table.concat(topAbilities, " | "))
            end
        end
        return
    end

    -- Report group data — use the shared UI helper so the report honors the
    -- window's segment selection (Current / Overall / past fight) instead of
    -- always reading the live segment.
    local modeLabel = reportMode == "healing" and "Healing" or "Damage"
    local psLabel = reportMode == "healing" and "HPS" or "DPS"

    local rows, total, totalPS, repDuration
    if EDM.UI and EDM.UI.BuildReportData then
        rows, total, totalPS, repDuration = EDM.UI:BuildReportData(reportMode, reportCount, instance)
    end

    -- Fallback: if the UI helper isn't available, read the live segment directly.
    if not rows or #rows == 0 then
        local displayMode = reportMode == "healing" and C.DISPLAY_MODE.HEALING_DONE or C.DISPLAY_MODE.DAMAGE_DONE
        local actors = DB:GetSortedActors(segment, displayMode)
        if actors and #actors > 0 then
            rows = {}
            local maxReport = math.min(reportCount, #actors)
            for i = 1, maxReport do
                local actor = actors[i]
                local value = reportMode == "healing" and (actor.healing or 0) or (actor.damage or 0)
                if value > 0 then
                    rows[#rows + 1] = { name = actor.name or "Unknown", value = value, perSecond = value / duration }
                end
            end
            total = reportMode == "healing" and (segment.totalHealing or 0) or (segment.totalDamage or 0)
            totalPS = total / duration
            repDuration = duration
        end
    end

    if not rows or #rows == 0 then
        -- One format string per language. Gluing L["No"], the raw English
        -- mode word and L["data to report"] together produced "Nein damage
        -- Daten zum Melden": the wrong "No" (the yes/no answer beat the
        -- "none of" one), an untranslated mode, and word order no language
        -- but English can use.
        local modeWord = reportMode == "healing" and "Healing" or "Damage"
        self:Print(string.format(L["No %s data to report"] or "No %s data to report",
            L[modeWord] or modeWord))
        return
    end

    duration = repDuration or duration

    SendMsg(string.format("--- EpicDM %s Report (%s) ---", modeLabel, Utils.FormatTime(duration)))

    for i, row in ipairs(rows) do
        SendMsg(string.format("%d. %s - %s (%s %s)",
            i,
            row.name or "Unknown",
            Utils.FormatNumber(row.value),
            Utils.FormatNumber(row.perSecond),
            psLabel
        ))
    end

    -- Total line
    SendMsg(string.format("Total: %s %s (%s %s)",
        Utils.FormatNumber(total or 0),
        modeLabel:lower(),
        Utils.FormatNumber(totalPS or 0),
        psLabel
    ))
end

-- Show chat report menu (for UI button) - using custom menu for reliable clicks
function Core:ShowReportMenu(parentFrame, instance)
    -- The report is about the window whose button was pressed, not the first one.
    self.reportInstance = instance
    if not self.reportMenu then
        self.reportMenu = self:CreateReportMenu()
    end

    -- Position at cursor
    local x, y = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    self.reportMenu:ClearAllPoints()
    self.reportMenu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale, y / scale)
    self.reportMenu:Show()
    self.reportMenu:Raise()
end

function Core:CreateReportMenu()
    local menu = CreateFrame("Frame", "EDMReportMenu", UIParent, "BackdropTemplate")
    menu:SetSize(160, 280)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetFrameLevel(200)
    menu:EnableMouse(true)
    menu:SetClampedToScreen(true)

    menu:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 }
    })
    menu:SetBackdropColor(0.08, 0.08, 0.12, 0.98)
    menu:SetBackdropBorderColor(0.3, 0.3, 0.4, 1)

    local yOffset = -4

    local function CreateHeader(text, color)
        local header = menu:CreateFontString(nil, "OVERLAY")
        EDM_SF(header, EDM_F(), 10, "OUTLINE")
        header:SetPoint("TOPLEFT", 8, yOffset)
        header:SetText(color .. (L[text] or text) .. "|r")
        yOffset = yOffset - 16
    end

    local function CreateMenuItem(text, command)
        local btn = CreateFrame("Button", nil, menu)
        btn:SetSize(144, 18)
        btn:SetPoint("TOPLEFT", 8, yOffset)

        btn.bg = btn:CreateTexture(nil, "BACKGROUND")
        btn.bg:SetAllPoints()
        btn.bg:SetColorTexture(0.15, 0.15, 0.2, 0)

        btn.text = btn:CreateFontString(nil, "OVERLAY")
        EDM_SF(btn.text, EDM_F(), 10, "")
        -- a small picture for the channel, the label in the player's language
        local CHAN = { Say = "chan_say", Party = "chan_party", Raid = "chan_raid", Instance = "chan_instance",
                       Guild = "chan_guild", Officer = "chan_officer", Whisper = "chan_whisper" }
        local ic = CHAN[text]
        local textX = 4
        if ic then
            btn.icon = btn:CreateTexture(nil, "ARTWORK")
            btn.icon:SetSize(12, 12)
            btn.icon:SetPoint("LEFT", 4, 0)
            btn.icon:SetTexture("Interface\\AddOns\\EpicDamageMeter\\Textures\\" .. ic)
            btn.icon:SetVertexColor(0.85, 0.88, 0.95, 1)
            textX = 20
        end
        btn.text:SetPoint("LEFT", textX, 0)
        btn.text:SetText(L[text] or text)
        btn.text:SetTextColor(0.9, 0.9, 0.9, 1)

        btn:SetScript("OnEnter", function()
            btn.bg:SetColorTexture(0.25, 0.25, 0.35, 1)
        end)
        btn:SetScript("OnLeave", function()
            btn.bg:SetColorTexture(0.15, 0.15, 0.2, 0)
        end)
        btn:SetScript("OnClick", function()
            Core:ReportToChat(command, Core.reportInstance)
            menu:Hide()
        end)

        yOffset = yOffset - 20
        return btn
    end

    -- Build menu
    CreateHeader("Report to Chat", "|cff00ff00")

    yOffset = yOffset - 4
    CreateHeader("Damage", "|cffff6666")
    CreateMenuItem("Say", "report say damage 5")
    CreateMenuItem("Party", "report party damage 5")
    CreateMenuItem("Raid", "report raid damage 5")
    CreateMenuItem("Instance", "report instance damage 5")

    yOffset = yOffset - 4
    CreateHeader("Healing", "|cff66ff66")
    CreateMenuItem("Party", "report party healing 5")
    CreateMenuItem("Raid", "report raid healing 5")

    yOffset = yOffset - 4
    CreateHeader("My Stats", "|cff6699ff")
    CreateMenuItem("Say", "report say own")
    CreateMenuItem("Party", "report party own")
    CreateMenuItem("Guild", "report guild own")

    -- Adjust menu height
    menu:SetHeight(-yOffset + 8)

    -- Close on world click
    menu:SetScript("OnUpdate", function()
        if not menu:IsMouseOver() and IsMouseButtonDown("LeftButton") then
            C_Timer.After(0.1, function()
                if menu:IsShown() and not menu:IsMouseOver() then
                    menu:Hide()
                end
            end)
        end
    end)

    menu:Hide()
    return menu
end

-- Update window visibility based on settings
function Core:UpdateVisibility(inCombat)
    if not EDM.UI then return end
    if EDM.UI.ApplyClickThrough then EDM.UI:ApplyClickThrough(inCombat) end

    local vis = self.db and self.db.profile and self.db.profile.visibility
    if not vis then return end

    local mainFrame = EDM.UI.mainFrame
    if not mainFrame then return end
    local wasShown = mainFrame:IsShown()

    -- Check restrictions
    local isRestricted = false

    if vis.showOnlyInGroup and not IsInGroup() then
        isRestricted = true
    end

    if vis.showOnlyInInstance then
        local inInstance = IsInInstance()
        if not inInstance then isRestricted = true end
    end

    if vis.hideInPvP then
        local instanceType = select(2, IsInInstance())
        if instanceType == "pvp" or instanceType == "arena" then
            isRestricted = true
        end
    end

    if isRestricted then
        self:HideWindow()
        return
    end

    if inCombat then
        -- Hide in combat (opposite of autoShow — for threatmeter overlay use case)
        if vis.hideInCombat and wasShown then
            self:HideWindow()
            return
        end
        if vis.autoShow and not wasShown then
            self:ShowWindow()
        end
        -- Apply in-combat alpha (separate combat alpha OR restore full opacity)
        if mainFrame:IsShown() then
            local alpha
            if vis.combatAlpha then
                alpha = vis.inCombatAlpha or 1.0
            else
                alpha = self.db.profile.window.opacity or 1
            end
            for _, inst in pairs(EDM.UI.instances) do
                if inst and inst.frame then inst.frame:SetAlpha(alpha) end
            end
        end
    else
        -- Show after combat if hideInCombat was active
        if vis.hideInCombat and not wasShown then
            self:ShowWindow()
        end
        if vis.autoHide and wasShown then
            C_Timer.After(3, function()
                if not self.inCombat and mainFrame:IsShown() and vis.autoHide then
                    self:HideWindow()
                end
            end)
        end
        -- Apply out-of-combat alpha
        if mainFrame:IsShown() and not vis.autoHide then
            local alpha
            if vis.combatAlpha then
                alpha = vis.outOfCombatAlpha or 0.7
            elseif vis.fadeOutOfCombat then
                alpha = vis.fadeOpacity or 0.5
            else
                alpha = self.db.profile.window.opacity or 1
            end
            for _, inst in pairs(EDM.UI.instances) do
                if inst and inst.frame then inst.frame:SetAlpha(alpha) end
            end
        end
    end
end

-- Check visibility conditions (for group/instance changes)
function Core:CheckVisibilityConditions()
    self:UpdateVisibility(self.inCombat)
end

-- Show window (show all instances)
function Core:ShowWindow()
    if not EDM.UI then return end
    for _, inst in pairs(EDM.UI.instances) do
        if inst and inst.frame then inst.frame:Show() end
    end
    EDM.UI:Refresh()
end

-- Hide window (hide all instances)
function Core:HideWindow()
    if not EDM.UI then return end
    for _, inst in pairs(EDM.UI.instances) do
        if inst and inst.frame then inst.frame:Hide() end
    end
end

-- Toggle window
function Core:ToggleWindow()
    if not EDM.UI then return end
    local anyVisible = false
    for _, inst in pairs(EDM.UI.instances) do
        if inst and inst.frame and inst.frame:IsShown() then
            anyVisible = true
            break
        end
    end
    if anyVisible then
        for _, inst in pairs(EDM.UI.instances) do
            if inst and inst.frame then inst.frame:Hide() end
        end
    else
        for _, inst in pairs(EDM.UI.instances) do
            if inst and inst.frame then inst.frame:Show() end
        end
        EDM.UI:Refresh()
    end
end

-- Toggle lock
function Core:ToggleLock()
    self.db.profile.locked = not self.db.profile.locked

    if EDM.UI then
        EDM.UI:SetLocked(self.db.profile.locked)
    end

    self:Print((L["Window"] or "Window") .. " " .. (self.db.profile.locked and (L["locked"] or "locked") or (L["unlocked"] or "unlocked")))
end

-- Toggle graph
function Core:ToggleGraph()
    if EDM.UI and EDM.UI.graphFrame then
        if EDM.UI.graphFrame:IsShown() then
            EDM.UI.graphFrame:Hide()
        else
            EDM.UI.graphFrame:Show()
        end
    end
end

-- Toggle minimap
function Core:ToggleMinimap()
    self.db.profile.minimap.hide = not self.db.profile.minimap.hide

    if self.db.profile.minimap.hide then
        LDBIcon:Hide(ADDON_NAME)
    else
        LDBIcon:Show(ADDON_NAME)
    end
end

-- Open config
function Core:OpenConfig()
    if EDM.Config then
        EDM.Config:ShowQuickPanel()
    end
end

-- Reset data
function Core:Reset()
    DB:Reset()
    self:Print(L["Data reset"] or "Data reset")
end

-- Play sound
function Core:PlaySound(soundName)
    -- Try LSM first
    local soundFile = LSM:Fetch("sound", soundName)
    if soundFile and soundFile ~= "" and soundFile ~= "None" then
        PlaySoundFile(soundFile, "Master")
        return
    end

    -- Fallback to built-in WoW sounds
    local builtInSounds = {
        ["Combat Start"] = SOUNDKIT.READY_CHECK,
        ["Combat End"] = SOUNDKIT.UI_RAID_BOSS_DEFEATED,
        ["New Record"] = SOUNDKIT.UI_PERSONAL_BEST_BANNER_CHEER,
        ["Alert"] = SOUNDKIT.ALARM_CLOCK_WARNING_2,
    }

    local soundID = builtInSounds[soundName]
    if soundID then
        PlaySound(soundID, "Master")
    end
end

-- Get current display mode name
function Core:GetDisplayModeName()
    local mode = self.db.profile.display.mode
    return C.DISPLAY_MODE_NAMES[mode] or "Damage Done"
end

-- Set display mode
function Core:SetDisplayMode(mode)
    if C.DISPLAY_MODE_NAMES[mode] then
        self.db.profile.display.mode = mode
        if EDM.UI then
            EDM.UI:Refresh()
        end
    end
end

-- Cycle display mode
function Core:CycleDisplayMode()
    local currentMode = self.db.profile.display.mode
    local nextMode = currentMode + 1

    -- Find next valid mode
    while not C.DISPLAY_MODE_NAMES[nextMode] do
        nextMode = nextMode + 1
        if nextMode > 12 then
            nextMode = 1
        end
        if nextMode == currentMode then
            break
        end
    end

    self:SetDisplayMode(nextMode)
end

-- Get data for current display
function Core:GetDisplayData()
    local segmentIndex = self.db.profile.display.segment
    local segment

    if segmentIndex == C.SEGMENT_TYPE.OVERALL then
        segment = DB.Data.overallSegment
    else
        segment = DB.Data.currentSegment
    end

    if not segment then return {} end

    local mode = self.db.profile.display.mode
    return DB:GetSortedActors(segment, mode)
end

-- Addon compartment click handler (for addon list button)
function EpicDamageMeter_OnAddonCompartmentClick(addonName, buttonName)
    if buttonName == "LeftButton" then
        Core:ToggleWindow()
    elseif buttonName == "RightButton" then
        Core:OpenConfig()
    end
end

-- Make Core globally accessible
_G.EpicDamageMeterCore = Core

-- Fallback: if AceAddon doesn't fire OnInitialize (MoP Classic), start via PLAYER_LOGIN.
local fallbackFrame = CreateFrame("Frame")
fallbackFrame:RegisterEvent("PLAYER_LOGIN")
fallbackFrame:SetScript("OnEvent", function(self, event)
    self:UnregisterEvent("PLAYER_LOGIN")
    -- Use C_Timer if available, otherwise a simple OnUpdate delay
    local function doFallback()
        if not EDM.db then
            Utils.Debug("Fallback initialization triggered")
            if Core.OnInitialize and not Core.initialized then
                Core:OnInitialize()
            end
        end
        if EDM.db and not Core.initialized then
            if Core.OnEnable then
                Core:OnEnable()
            end
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0.5, doFallback)
    else
        -- C_Timer polyfill fallback for very old clients
        local timer = CreateFrame("Frame")
        local elapsed = 0
        timer:SetScript("OnUpdate", function(self, dt)
            elapsed = elapsed + dt
            if elapsed >= 0.5 then
                self:SetScript("OnUpdate", nil)
                doFallback()
            end
        end)
    end
end)
