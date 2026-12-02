--[[
    EpicDamageMeter – Core (Retail)
    Addon lifecycle: init, combat events, C_DamageMeter sync, visibility.
    Uses AceAddon-3.0 for event dispatch and timer management.
]]

local ADDON_NAME, EDM = ...
if not EDM.useMeterAPI then return end  -- also runs on Forever, which has no addon combat log

local pairs, ipairs, type, pcall, select = pairs, ipairs, type, pcall, select
local tonumber, tostring = tonumber, tostring
local math_min, math_max = math.min, math.max
local string_format = string.format
local table_insert, table_concat, table_sort = table.insert, table.concat, table.sort
local GetTime, UnitGUID, UnitName = GetTime, UnitGUID, UnitName
local IsInGroup, IsInRaid, IsInInstance = IsInGroup, IsInRaid, IsInInstance
local CreateFrame = CreateFrame
local C_Timer = C_Timer

-- WoW 12.0: Secret Values check
local issecretvalue = issecretvalue or function() return false end

-- Safely read a number - delegates to Utils.ResolveNumber for Secret Value handling.
local function safeNumber(val, fallback)
    if val == nil then return fallback or 0 end
    -- Use ResolveNumber if available (loaded after Utils.lua)
    if EDM.Utils and EDM.Utils.ResolveNumber then
        local n = EDM.Utils.ResolveNumber(val)
        return (n ~= 0 and n) or fallback or 0
    end
    return tonumber(val) or fallback or 0
end

-- Safely read a string from a potentially Secret Value.
-- Uses pcall to avoid taint errors on string comparison.
local function safeString(val, fallback)
    if val == nil then return fallback end
    -- tostring() of a secret is a secret string, and the comparison below then
    -- fails inside its pcall and let it through. A secret stored here reached
    -- the segment's name, the saved fight list and every label that reads it.
    if issecretvalue and issecretvalue(val) then return fallback end
    local ok, s = pcall(tostring, val)
    if not ok or not s then return fallback end
    -- Compare in pcall to avoid taint errors
    local ok2, isBlank = pcall(function() return s == "" or s == "?" end)
    if ok2 and isBlank then return fallback end
    return s
end

-- Ace3 Libraries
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

-- Blizzard C_DamageMeter session tracking (like other meters)
-- Maps our segment index to Blizzard sessionId for expired sessions
Core.blzSessionIds = {}       -- { [segmentIndex] = blzSessionId }
Core.latestBlzSessionId = nil -- Most recent session ID from DAMAGE_METER_COMBAT_SESSION_UPDATED

-- ============================================================================
-- Event registration — Midnight 12.0 API
-- ============================================================================
-- In Midnight 12.0, Frame:RegisterEvent fires ADDON_ACTION_FORBIDDEN for most
-- combat / unit / roster events. The canonical replacement is the global
-- EventRegistry (a CallbackRegistryMixin from SharedXML/CallbackRegistry.lua):
--
--   EventRegistry:RegisterFrameEventAndCallback(eventName, fn, owner, ...)
--   EventRegistry:RegisterCallback(customEvent, fn, owner, ...)
--   EventRegistry:UnregisterFrameEventAndCallback(eventName, owner)
--
-- Callback signature: function(ownerID, ...eventArgs)  — no event-name arg!
-- The owner is whatever we pass in (usually a stable string).
--
-- COMBAT_LOG_EVENT_UNFILTERED is no longer registerable at all on Retail —
-- 12.0 removed addon CLEU access entirely. Damage tracking flows through
-- C_DamageMeter (serverCombatTicker polls GetCombatSessionFromType each tick).
--
-- ENCOUNTER_STATE_CHANGED is NOT a real frame event; it's a custom callback
-- on EncounterJournal. We rely on ENCOUNTER_START / ENCOUNTER_END instead.
local EDM_EVENT_OWNER = "EpicDamageMeter_Core"

-- Reset state guard, exposed so OnEnable can flip it once init is complete.
Core.eventFrame = nil   -- Legacy hook target; OnDisable still tolerates nil.

-- Drops events that fire before Core.initialized = true. Without this guard,
-- callbacks dispatched between addon file load and the end of OnEnable would
-- touch uninitialised DB / UI tables and throw runtime errors. OnEnable
-- manually replays the initial PLAYER_ENTERING_WORLD after init completes.
local function guard(fn)
    return function(ownerID, ...)
        if Core.initialized then return fn(...) end
    end
end

-- One pcall per registration. This block runs at FILE LOAD, so a single
-- throw here would skip every registration after it and leave the addon
-- half-wired with nothing to show why. That matters now that this core also
-- serves Forever: on the modern engine an unknown event name is refused
-- rather than ignored, and a client that ships 1.x content may not carry
-- every event this list asks for. Where registration succeeds nothing
-- changes; the Classic core has done it this way for a while
-- (Utils.SafeRegisterEvents).
local function regFrameEvent(event, fn)
    local ok, err = pcall(EventRegistry.RegisterFrameEventAndCallback,
        EventRegistry, event, fn, EDM_EVENT_OWNER)
    if not ok then
        local U = EDM.Utils
        if U and U.LogError then
            U.LogError("EVENT", "RegisterFrameEventAndCallback failed for",
                tostring(event), "-", tostring(err))
        end
    end
    return ok
end

if EventRegistry and EventRegistry.RegisterFrameEventAndCallback then
    regFrameEvent("PLAYER_REGEN_DISABLED",
        guard(function(...) Core:OnCombatStart() end))
    regFrameEvent("PLAYER_REGEN_ENABLED",
        guard(function(...) Core:OnRegenEnabled() end))
    regFrameEvent("ENCOUNTER_START",
        guard(function(...) Core:OnEncounterStart("ENCOUNTER_START", ...) end))
    regFrameEvent("ENCOUNTER_END",
        guard(function(...) Core:OnEncounterEnd("ENCOUNTER_END", ...) end))
    regFrameEvent("ZONE_CHANGED_NEW_AREA",
        guard(function(...) Core:OnZoneChanged("ZONE_CHANGED_NEW_AREA", ...) end))
    regFrameEvent("PLAYER_ENTERING_WORLD",
        guard(function(...) Core:OnPlayerEnteringWorld("PLAYER_ENTERING_WORLD", ...) end))
    -- Flush the full fight history (including the current fight) right before
    -- SavedVariables are written on reload/logout, so nothing on screen is lost.
    regFrameEvent("PLAYER_LOGOUT",
        guard(function(...) Core:OnLogout("PLAYER_LOGOUT", ...) end))
    regFrameEvent("GROUP_ROSTER_UPDATE",
        guard(function(...) Core:OnGroupRosterUpdate() end))
    regFrameEvent("UNIT_PET",
        guard(function(...) Core:OnUnitPet("UNIT_PET", ...) end))
    regFrameEvent("UNIT_THREAT_LIST_UPDATE",
        guard(function(...) Core:OnThreatUpdate("UNIT_THREAT_LIST_UPDATE", ...) end))
    regFrameEvent("PLAYER_TARGET_CHANGED",
        guard(function(...) Core:OnThreatUpdate("PLAYER_TARGET_CHANGED", ...) end))
end

-- DAMAGE_METER_* are ordinary frame events (the reference registers them on a
-- frame). EventRegistry only hears a frame event that was registered as one:
-- RegisterCallback alone never fires, so these handlers were dead and the
-- session id they track stayed nil on every meter client.
if C_DamageMeter and EventRegistry and EventRegistry.RegisterFrameEventAndCallback then
    regFrameEvent("DAMAGE_METER_COMBAT_SESSION_UPDATED",
        guard(function(...) Core:OnDamageMeterSessionUpdated("DAMAGE_METER_COMBAT_SESSION_UPDATED", ...) end))
    regFrameEvent("DAMAGE_METER_CURRENT_SESSION_UPDATED",
        guard(function(...) Core:OnDamageMeterCurrentUpdated("DAMAGE_METER_CURRENT_SESSION_UPDATED", ...) end))
    regFrameEvent("DAMAGE_METER_RESET",
        guard(function(...) Core:OnDamageMeterReset("DAMAGE_METER_RESET", ...) end))
end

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

-- Deep copy utility (fills missing keys from src into dest)
local function deepCopyDefaults(src, dest)
    for k, v in pairs(src) do
        if type(v) == "table" then
            dest[k] = dest[k] or {}
            if type(dest[k]) == "table" then
                deepCopyDefaults(v, dest[k])
            end
        elseif dest[k] == nil then
            dest[k] = v
        end
    end
end

-- Full deep clone (creates completely independent copy)
local function deepClone(src)
    if type(src) ~= "table" then return src end
    local copy = {}
    for k, v in pairs(src) do
        copy[k] = deepClone(v)
    end
    return copy
end

-- Addon initialization
function Core:OnInitialize()
    -- Initialize database directly using SavedVariables (bypasses AceDB compatibility issues)
    -- If this runs before the client has attached the saved variables, the
    -- global is nil and the line below installs an EMPTY table in its place.
    -- Everything then reads from that empty table -- no stored window
    -- position, no completed-setup flag -- and at logout the file on disk is
    -- overwritten with it, losing the previous session. The file kept showing
    -- exactly one session's worth of data for precisely this reason.
    -- Recorded on the pass that actually builds the database, not on a pass
    -- that defers: the deferred first attempt legitimately sees nil, and
    -- reporting that would be stale by the time anyone reads it.
    local svMissingNow = (_G["EpicDamageMeterDB"] == nil)

    -- Confirmed on a live client with /edm diag ("SV present at init: NO").
    -- Building the database now would install that empty table as the global,
    -- and every read for the rest of the session -- window position, the
    -- completed-setup flag -- would come back empty, then overwrite the file
    -- at logout. So do not build anything yet: the saved variables are
    -- attached by the time this addon's own ADDON_LOADED fires, so wait for
    -- that and start over.
    --
    -- On a client that has them ready, this branch never runs and nothing
    -- about startup changes.
    if _G["EpicDamageMeterDB"] == nil and not EDM._svDeferred then
        EDM._svDeferred = true
        -- Three ways back in, because the obvious one alone is not enough.
        -- If this addon is initialised FROM its own ADDON_LOADED -- which is
        -- the normal case -- that event has already fired and will never fire
        -- again, so waiting on it by itself would wait forever. PLAYER_LOGIN
        -- covers that, and the timer covers a load that happens after
        -- PLAYER_LOGIN has also passed.
        local resumed = false
        local function resume()
            if resumed or EDM.db then return end
            resumed = true
            Core:OnInitialize()
            -- AceAddon already ran OnEnable while we had no database; it
            -- bailed out early (see the guard there), so run it now.
            if not Core._enabledAfterDefer then
                Core._enabledAfterDefer = true
                pcall(Core.OnEnable, Core)
            end
        end

        local waiter = CreateFrame("Frame")
        waiter:RegisterEvent("ADDON_LOADED")
        waiter:RegisterEvent("PLAYER_LOGIN")
        waiter:SetScript("OnEvent", function(frame, event, addonName)
            if event == "ADDON_LOADED" and addonName ~= "EpicDamageMeter" then return end
            frame:UnregisterAllEvents()
            resume()
        end)
        C_Timer.After(1, resume)
        return
    end

    EDM._svWasNil = svMissingNow

    -- Storage is AceDB, the same library the Classic core uses and the same
    -- one our other addon uses -- both of which keep a window position across
    -- a reload on the client where this one did not.
    --
    -- What was here before built the same structure by hand, reading
    -- _G["EpicDamageMeterDB"] at whatever moment this function happened to
    -- run and installing an empty table when it was not there yet. AceDB
    -- owns that table instead, and its on-disk layout is identical --
    -- sv.profiles, sv.profileKeys, sv.char keyed "Name - Realm" -- so
    -- existing saved settings are picked up unchanged, not reset.
    --
    -- The extra fields below are kept because the profile commands in this
    -- file address the raw tables directly.
    local ace = AceDB:New("EpicDamageMeterDB", C.DEFAULT_SETTINGS, true)

    local sv = _G["EpicDamageMeterDB"]
    sv.profiles = sv.profiles or {}
    sv.profileKeys = sv.profileKeys or {}
    sv.char = sv.char or {}

    local playerName = UnitName("player") or "Unknown"
    local realmName = GetRealmName() or "Unknown"
    local charKey = playerName .. " - " .. realmName
    local activeProfileName = sv.profileKeys[charKey] or "Default"

    self.db = {
        profile = ace.profile,
        char = ace.char,
        sv = sv,
        _ace = ace,
        _charKey = charKey,
        _activeProfile = activeProfileName,
    }
    EDM.db = self.db

    -- Apply saved language preference now that DB is ready (see Core_Classic).
    if _G.EpicDamageMeter_ApplyLocale then
        local code = self.db.profile and self.db.profile.language
        if not code or code == "auto" then code = GetLocale and GetLocale() or "enUS" end
        _G.EpicDamageMeter_ApplyLocale(code)
    end

    -- On Retail, pet merge is always ON (C_DamageMeter pre-merges pets, can't unmerge).
    -- Force it in case a saved profile had it set to false.
    if self.db.profile and self.db.profile.combat then
        self.db.profile.combat.mergePlayerPets = true
    end

    -- ══════════════════════════════════════════════════════════
    -- PROFILE MANAGEMENT API
    -- ══════════════════════════════════════════════════════════

    -- Get list of all profile names
    function self.db:GetProfiles()
        local list = {}
        for name in pairs(sv.profiles) do
            list[#list + 1] = name
        end
        table.sort(list)
        return list
    end

    -- Get current profile name
    function self.db:GetCurrentProfile()
        return self._activeProfile
    end

    -- Create a new profile (optionally copy from another)
    function self.db:CreateProfile(name, copyFrom)
        if not name or name == "" then return false, "Empty name" end
        if sv.profiles[name] then return false, "Profile already exists" end

        if copyFrom and sv.profiles[copyFrom] then
            sv.profiles[name] = deepClone(sv.profiles[copyFrom])
        else
            sv.profiles[name] = {}
            if C.DEFAULT_SETTINGS and C.DEFAULT_SETTINGS.profile then
                deepCopyDefaults(C.DEFAULT_SETTINGS.profile, sv.profiles[name])
            end
        end
        return true
    end

    -- Switch to a different profile
    function self.db:SetProfile(name)
        if not name or not sv.profiles[name] then return false, "Profile not found" end

        -- Save current window state (all instances) into current profile before switching
        if EDM.UI and EDM.UI.instances then
            local oldProfile = self.profile
            if oldProfile then
                oldProfile._windows = oldProfile._windows or {}
                for id, inst in pairs(EDM.UI.instances) do
                    if inst and inst.frame then
                        local point, _, relPoint, x, y = inst.frame:GetPoint()
                        local w, h = inst.frame:GetSize()
                        oldProfile._windows[id] = {
                            point = point,
                            relPoint = relPoint,
                            x = x,
                            y = y,
                            width = w,
                            height = h,
                            scale = inst.frame:GetScale(),
                            mode = inst.mode,
                        }
                    end
                end
            end
        end

        -- Switch profile. AceDB owns the storage now, so the switch goes
        -- through it: setting sv.profileKeys by hand would leave AceDB's own
        -- profile pointer on the previous table, and everything reading
        -- through it would keep seeing the old settings.
        if self._ace and self._ace.SetProfile then
            pcall(self._ace.SetProfile, self._ace, name)
            self.profile = self._ace.profile
        else
            sv.profileKeys[self._charKey] = name
            self.profile = sv.profiles[name]
        end
        self._activeProfile = name

        -- Apply defaults in case profile is missing keys
        if C.DEFAULT_SETTINGS and C.DEFAULT_SETTINGS.profile then
            deepCopyDefaults(C.DEFAULT_SETTINGS.profile, self.profile)
        end

        -- Update global reference
        EDM.db = self

        -- Refresh UI — apply new profile visual settings (fonts, colors, textures)
        if EDM.UI and EDM.UI.ApplySettings then
            pcall(EDM.UI.ApplySettings, EDM.UI)
        end

        -- Restore per-instance position/size/mode from new profile
        if EDM.UI and EDM.UI.instances and self.profile._windows then
            for id, inst in pairs(EDM.UI.instances) do
                local saved = self.profile._windows[id]
                if saved and inst.frame then
                    -- Restore size
                    if saved.width then inst.frame:SetWidth(saved.width) end
                    if saved.height then inst.frame:SetHeight(saved.height) end
                    if saved.scale then inst.frame:SetScale(saved.scale) end
                    -- Restore position
                    if saved.point then
                        inst.frame:ClearAllPoints()
                        inst.frame:SetPoint(saved.point, UIParent, saved.relPoint or saved.point, saved.x or 0, saved.y or 0)
                    end
                    -- Restore display mode
                    if saved.mode and inst.SetMode then
                        pcall(inst.SetMode, inst, saved.mode)
                    end
                    -- Sync charSettings
                    inst:SavePosition()
                end
            end
        end

        return true
    end

    -- Delete a profile
    function self.db:DeleteProfile(name)
        if name == "Default" then return false, "Cannot delete Default" end
        if not sv.profiles[name] then return false, "Profile not found" end

        sv.profiles[name] = nil

        -- Switch any characters using this profile back to Default
        for ck, pn in pairs(sv.profileKeys) do
            if pn == name then
                sv.profileKeys[ck] = "Default"
            end
        end

        -- If we just deleted our own active profile, switch to Default
        if self._activeProfile == name then
            self:SetProfile("Default")
        end
        return true
    end

    -- Copy profile settings from one to another
    function self.db:CopyProfile(fromName, toName)
        if not sv.profiles[fromName] then return false, "Source not found" end
        toName = toName or self._activeProfile
        if not sv.profiles[toName] then return false, "Target not found" end

        -- Deep clone source into target
        sv.profiles[toName] = deepClone(sv.profiles[fromName])

        -- If we copied into our active profile, refresh reference
        if toName == self._activeProfile then
            self.profile = sv.profiles[toName]
            EDM.db = self
            if EDM.UI and EDM.UI.ApplySettings then
                pcall(EDM.UI.ApplySettings, EDM.UI)
            end
        end
        return true
    end

    -- Reset current profile to defaults
    function self.db:ResetProfile()
        local name = self._activeProfile
        -- Preserve all window positions/sizes before wiping
        local savedWindows = sv.profiles[name] and sv.profiles[name]._windows and deepClone(sv.profiles[name]._windows)
        wipe(sv.profiles[name])
        if C.DEFAULT_SETTINGS and C.DEFAULT_SETTINGS.profile then
            deepCopyDefaults(C.DEFAULT_SETTINGS.profile, sv.profiles[name])
        end
        -- Restore window layouts
        if savedWindows then
            sv.profiles[name]._windows = savedWindows
        end
        self.profile = sv.profiles[name]
        EDM.db = self
        if EDM.UI and EDM.UI.ApplySettings then
            pcall(EDM.UI.ApplySettings, EDM.UI)
        end
        return true
    end

    -- Get character-to-profile mapping for display
    function self.db:GetProfileAssignments()
        local assignments = {}
        for ck, pn in pairs(sv.profileKeys) do
            assignments[ck] = pn
        end
        return assignments
    end

    -- Initialize database structures
    if DB and DB.Initialize then
        pcall(DB.Initialize, DB)
    end

    -- Register minimap icon
    if LDBIcon and self.db.profile and self.db.profile.minimap then
        -- Guarded: the slash commands below must exist even without the button.
        local okIcon, errIcon = pcall(function()
            LDBIcon:Register(ADDON_NAME, dataBroker, self.db.profile.minimap)
            pcall(Utils.StyleMinimapButton, ADDON_NAME)
            -- Explicitly apply saved hide state (LibDBIcon sometimes misses it during Register)
            if self.db.profile.minimap.hide then
                LDBIcon:Hide(ADDON_NAME)
            else
                LDBIcon:Show(ADDON_NAME)
            end
        end)
        if not okIcon then Utils.LogError("STARTUP", "minimap button: " .. tostring(errIcon)) end
    end

    -- Register slash commands (AceConsole method)
    self:RegisterChatCommand("edm", "SlashCommand")
    self:RegisterChatCommand("epicdm", "SlashCommand")
    self:RegisterChatCommand("epicdamagemeter", "SlashCommand")

    -- Fallback: direct slash command registration.
    -- This used to be load-bearing: the libs were renamed with an "-EDM"
    -- suffix, so the plain "AceConsole-3.0" mixin string in NewAddon() found
    -- nothing and RegisterChatCommand above silently no-opped. The libs use
    -- their standard names again, so the calls above work -- this stays only
    -- as a harmless safety net.
    SLASH_EPICDAMAGEMETER1 = "/edm"
    SLASH_EPICDAMAGEMETER2 = "/epicdm"
    SlashCmdList["EPICDAMAGEMETER"] = function(msg)
        Core:SlashCommand(msg)
    end

    Utils.DebugCat("CORE", "Initialized (Profile:", activeProfileName .. ")")
end

-- Addon enable
function Core:OnEnable()
    -- Nothing here works without the database, and OnInitialize may have
    -- deferred itself because the saved variables were not attached yet. The
    -- waiter it installed calls this again once they are.
    if not EDM.db then return end

    -- Events were registered at file load time (see top of file) to dodge the
    -- Midnight 12.0 restriction on Frame:RegisterEvent after the load phase.
    -- Nothing to do here for event setup.

    -- Whatever one of these runs into, the update timer below has to start: without
    -- it a window that already exists stays on "Waiting for combat" with nothing to
    -- show why. A failure is recorded and said out loud, since most players have
    -- Lua errors switched off.
    local function step(what, fn, ...)
        local ok, err = pcall(fn, ...)
        if not ok then
            Utils.LogError("STARTUP", what .. ": " .. tostring(err))
            self:Print("|cffff5555Startup error|r in " .. what .. ": " .. tostring(err))
        end
        return ok
    end

    -- Initialize Parser (must be done after player is loaded).
    if EDM.Parser then
        step("Parser", EDM.Parser.Initialize, EDM.Parser)
    end

    -- Create UI
    if EDM.UI then
        step("UI", EDM.UI.Initialize, EDM.UI)

        -- Apply saved geometry again now that the database is certainly up.
        -- See UI:RestoreAllGeometry for why once during Initialize is not
        -- enough. A short delay as well, because some clients finish wiring
        -- saved variables a frame or two after this point.
        if EDM.UI.RestoreAllGeometry then
            pcall(EDM.UI.RestoreAllGeometry, EDM.UI)
            C_Timer.After(0.5, function()
                pcall(EDM.UI.RestoreAllGeometry, EDM.UI)
            end)
        end

        -- "Start hidden" option: keep windows hidden on login so the player
        -- reveals them only via their configured key binding.
        if self.db and self.db.profile and self.db.profile.startHidden then
            step("start hidden", self.HideWindow, self)
        end
    end

    -- Start update timer
    self:StartUpdateTimer()

    -- Print load message
    self:Print(L["ADDON_LOADED"] or "EpicDamageMeter loaded. Type /edm config for settings, /edm help for all commands.")

    -- Check C_DamageMeter availability (primary data source in WoW 12.0)
    if C_DamageMeter then
        if C_DamageMeter.IsDamageMeterAvailable then
            local ok, available = pcall(C_DamageMeter.IsDamageMeterAvailable)
            if ok and not available then
                self:Print("|cffff9900Warning:|r Blizzard Damage Meter is disabled. Enable it in Options > Gameplay Enhancements for data to appear.")
            end
        end
        Utils.DebugCat("DATA", "C_DamageMeter API available")
    else
        self:Print("|cffff9900Warning:|r C_DamageMeter API not found. The meter has no data source on this client.")
    end

    -- Re-apply minimap icon state (LibDBIcon button may not exist during OnInitialize)
    if LDBIcon and self.db.profile and self.db.profile.minimap then
        if self.db.profile.minimap.hide then
            step("minimap button", LDBIcon.Hide, LDBIcon, ADDON_NAME)
        else
            step("minimap button", LDBIcon.Show, LDBIcon, ADDON_NAME)
        end
    end

    self.initialized = true
    self.needsFinalSync = false

    -- v2.4.3 migration: old profiles had refreshRate = 0.5 which feels sluggish.
    -- Clamp to the new default (0.3) so existing users benefit immediately.
    if self.db and self.db.profile and self.db.profile.display then
        local rr = self.db.profile.display.refreshRate
        if rr and rr >= 0.5 then
            self.db.profile.display.refreshRate = 0.3
            Utils.Debug("Migrated refreshRate from", rr, "to 0.3")
        end
    end

    -- Server combat detection ticker (like other meters)
    -- Polls C_DamageMeter to detect server-side combat state.
    -- In arenas/BGs, the server combat session may start before PLAYER_REGEN_DISABLED
    -- or persist after PLAYER_REGEN_ENABLED. This ticker ensures we render from
    -- C_DamageMeter even when our inCombat flag doesn't match server state.
    --
    -- Twice a second, not every frame: each poll makes the client build the
    -- whole session table (every source), so a zero-interval ticker meant one
    -- such table per rendered frame -- 60 to 240 a second -- for the entire
    -- session, in combat or not. The flag it sets only has to follow a state
    -- that lasts seconds.
    if C_DamageMeter and C_DamageMeter.GetCombatSessionFromType then
        self.serverInCombat = false
        self.serverCombatTicker = C_Timer.NewTicker(0.5, function()
            local ok, session = pcall(C_DamageMeter.GetCombatSessionFromType, 1, 0)
            if ok and session and session.totalAmount then
                local secret = issecretvalue(session.totalAmount)
                if secret then
                    if not self.serverInCombat then
                        self.serverInCombat = true
                        Utils.DebugCat("PVP", "Server combat detected (SecretValues active)")
                    end
                else
                    if self.serverInCombat then
                        self.serverInCombat = false
                        Utils.DebugCat("PVP", "Server combat ended (SecretValues resolved)")
                    end
                end
            end
        end)
    end

    -- Replay the initial PLAYER_ENTERING_WORLD that the guard dropped while
    -- we were initialising. This is the first PEW of the session/reload, so
    -- the OnPlayerEnteringWorld init block (overall segment + history load)
    -- still runs. isReloadingUi=true is a safe approximation: it triggers the
    -- same branch as isInitialLogin=true and survives both fresh logins and
    -- /reload (we can't distinguish here, but the handler treats them alike).
    C_Timer.After(0, function()
        if not self.peWReplayed then
            self.peWReplayed = true
            pcall(self.OnPlayerEnteringWorld, self, "PLAYER_ENTERING_WORLD", false, true)
        end
    end)

    -- Install the EDM entry in the in-game ESC menu so users can open the
    -- settings the same way SUI / Arena Core do (no slash command needed).
    self:InstallGameMenuButton()

    Utils.Debug("Core enabled")
end

-- ESC-menu button hook. Tries the modern Menu.ModifyMenu API (Midnight 12.0
-- has a dropdown version of the ESC menu) AND installs the legacy button
-- list entry — only one of the two surfaces actually renders on any given
-- client, so installing both is harmless and covers more setups.
--
-- The legacy button is repositioned on every OnShow so that it sits BELOW
-- every other visible button (including SUI / Arena Core / etc. that also
-- inject their own buttons). Previous version anchored to a hard-coded
-- GameMenuButtonAddons reference, which is nil on 12.0 — the button ended
-- up overlapping the title.
function Core:InstallGameMenuButton()
    if self._gameMenuHooked then return end
    self._gameMenuHooked = true

    local function openEDM()
        if self.OpenConfig then
            pcall(self.OpenConfig, self)
        end
        if _G.HideUIPanel and _G.GameMenuFrame then
            pcall(_G.HideUIPanel, _G.GameMenuFrame)
        end
    end

    local label = C.Wordmark(true)

    -- ── Modern path: dropdown menu (Midnight 12.0+) ──
    if _G.Menu and _G.Menu.ModifyMenu then
        pcall(_G.Menu.ModifyMenu, _G.Menu, "MENU_GAME",
            function(_, rootDescription)
                rootDescription:CreateDivider()
                rootDescription:CreateButton(label, openEDM)
            end)
        -- Fall through anyway: on clients that still show the legacy
        -- button list, the dropdown call is a no-op and we still need
        -- the button below.
    end

    -- ── Legacy path: append button to GameMenuFrame's button list ──
    if not _G.GameMenuFrame then return end

    -- Reuse the button if one already exists under our name. A second
    -- CreateFrame hands the global name to the new frame while the old one
    -- stays a child of the game menu; the error log showed exactly that --
    -- two frames both called EDMGameMenuButton -- and the two then picked
    -- each other as "the lowest button" below.
    local btn = _G.EDMGameMenuButton
    if not (btn and btn.GetParent and btn:GetParent() == _G.GameMenuFrame) then
        btn = CreateFrame("Button", "EDMGameMenuButton",
                          _G.GameMenuFrame, "GameMenuButtonTemplate")
    end
    btn:SetText(label)
    btn:SetScript("OnClick", openEDM)
    btn:SetSize(144, 22)  -- match Blizzard's other game-menu buttons
    btn:Hide()  -- shown by the OnShow hook after positioning

    -- True if `frame` is anchored to `root`, directly or through a chain of
    -- anchors. Anchoring `root` below such a frame would close a loop, and
    -- the client answers that with an error ("Cannot anchor to a region
    -- dependent on it"). Other addons put their own buttons under the lowest
    -- one -- which, after our first pass, is ours -- so this does happen.
    local function dependsOn(frame, root)
        local f = frame
        for _ = 1, 10 do
            if not (f and f.GetNumPoints and f.GetPoint) then return false end
            for i = 1, f:GetNumPoints() do
                local _, rel = f:GetPoint(i)
                if rel == root then return true end
            end
            local _, rel = f:GetPoint(1)
            if type(rel) ~= "table" or rel == _G.GameMenuFrame or rel == _G.UIParent then
                return false
            end
            f = rel
        end
        return false
    end

    local function isOurs(frame)
        local n = frame.GetName and frame:GetName()
        return n and n:find("^EDMGameMenuButton") ~= nil
    end

    -- Find the lowest (smallest screen y) visible Button in the frame,
    -- leaving out every button of ours and anything hanging off ours.
    local function findLowestButton()
        local lowest, lowestBottom = nil, math.huge
        for _, child in ipairs({ _G.GameMenuFrame:GetChildren() }) do
            if child ~= btn
               and not isOurs(child)
               and not dependsOn(child, btn)
               and type(child.IsObjectType) == "function"
               and child:IsObjectType("Button")
               and child:IsVisible() then
                local b = child:GetBottom()
                if b and b < lowestBottom then
                    lowestBottom = b
                    lowest = child
                end
            end
        end
        return lowest
    end

    local function reanchor()
        local target = findLowestButton()
        btn:ClearAllPoints()
        -- Protected: if the client still refuses the anchor, fall back to the
        -- bottom of the menu instead of raising an error out of a timer.
        local anchored = false
        if target then
            anchored = pcall(btn.SetPoint, btn, "TOP", target, "BOTTOM", 0, -2)
            if anchored then
                -- Match the width of the menu's buttons (SUI/AC also use the
                -- standard width, so anchoring to that width keeps the look
                -- consistent).
                local w = target:GetWidth()
                if w and w > 60 then btn:SetWidth(w) end
            end
        end
        if not anchored then
            btn:ClearAllPoints()
            btn:SetPoint("BOTTOM", _G.GameMenuFrame, "BOTTOM", 0, 12)
        end

        -- Ensure the parent frame is tall enough that our button is not
        -- clipped. Compute how much overhang there is and grow if needed.
        local frameBottom = _G.GameMenuFrame:GetBottom() or 0
        local btnBottom = btn:GetBottom() or frameBottom
        if btnBottom < frameBottom + 4 then
            local grow = (frameBottom - btnBottom) + 14
            _G.GameMenuFrame:SetHeight((_G.GameMenuFrame:GetHeight() or 0) + grow)
        end

        btn:Show()
    end

    -- HookScript runs AFTER Blizzard's own OnShow. Defer one tick so other
    -- addons (SUI, Arena Core) get their buttons positioned first — we
    -- want to sit below them, not above. Without the defer we sometimes
    -- anchor before they appear and end up not at the bottom.
    _G.GameMenuFrame:HookScript("OnShow", function()
        C_Timer.After(0, reanchor)
        -- And once more on the next tick in case more addons are still
        -- inserting buttons. Cheap.
        C_Timer.After(0.05, reanchor)
    end)
end

-- Addon disable
function Core:OnDisable()
    self:UnregisterAllEvents()

    -- Unhook EventRegistry callbacks installed at file load.
    if EventRegistry then
        local frameEvents = {
            "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
            "ENCOUNTER_START", "ENCOUNTER_END",
            "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD",
            "GROUP_ROSTER_UPDATE", "UNIT_PET",
            "UNIT_THREAT_LIST_UPDATE", "PLAYER_TARGET_CHANGED",
        }
        if EventRegistry.UnregisterFrameEventAndCallback then
            for _, ev in ipairs(frameEvents) do
                pcall(EventRegistry.UnregisterFrameEventAndCallback, EventRegistry, ev, EDM_EVENT_OWNER)
            end
        end
        if EventRegistry.UnregisterCallback then
            pcall(EventRegistry.UnregisterCallback, EventRegistry, "DAMAGE_METER_COMBAT_SESSION_UPDATED",  EDM_EVENT_OWNER)
            pcall(EventRegistry.UnregisterCallback, EventRegistry, "DAMAGE_METER_CURRENT_SESSION_UPDATED", EDM_EVENT_OWNER)
            pcall(EventRegistry.UnregisterCallback, EventRegistry, "DAMAGE_METER_RESET",                   EDM_EVENT_OWNER)
        end
    end

    self:CancelAllTimers()
    if self.serverCombatTicker then
        self.serverCombatTicker:Cancel()
        self.serverCombatTicker = nil
    end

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

-- Register all events.
-- No-op on Retail (Midnight 12.0): events are pre-registered at file load
-- (see Core.eventFrame setup near the top of this file). The function is
-- kept for API compatibility with code paths that still call it.
function Core:RegisterEvents()
    -- Intentionally empty — see Core.eventFrame setup at file scope.
    Utils.Debug("Core:RegisterEvents() called (no-op; events pre-registered at file load)")
end

-- Start update timer
function Core:StartUpdateTimer()
    -- Cancel existing timers
    if self.updateTimer then
        pcall(function() self:CancelTimer(self.updateTimer) end)
        self.updateTimer = nil
    end
    if self.updateTicker then
        pcall(function() self.updateTicker:Cancel() end)
        self.updateTicker = nil
    end

    local interval = (self.db and self.db.profile and self.db.profile.display and self.db.profile.display.refreshRate) or C.UPDATE_INTERVAL or 0.3
    -- Clamp to minimum 0.1s (0.1-0.3s feels responsive for live updates)
    if interval < 0.1 then interval = 0.1 end
    -- Broadcaster Tools > "60 Updates per Second": every frame. The switch
    -- was saved and the timer never looked at it.
    local bc = self.db and self.db.profile and self.db.profile.broadcaster
    if bc and bc.sixtyUpdatesPerSec then interval = 1 / 60 end

    -- Always use C_Timer.NewTicker as primary - more reliable than AceTimer
    -- because we can't control which version of AceTimer is loaded
    self.updateTicker = C_Timer.NewTicker(interval, function()
        Core:OnUpdateTimer()
    end)

    Utils.Debug("Update timer started with interval:", interval)
end

-- Update timer callback
function Core:OnUpdateTimer()
    if not self.initialized then return end

    -- On Retail 12.0, ALWAYS try C_DamageMeter
    -- first as the primary rendering source. It has live data during combat AND
    -- retains session data after combat until reset. The fallback to Database
    -- (UpdateBars) inside UpdateFromDamageMeter handles the case where
    -- C_DamageMeter returns nil (e.g. no session yet, or unsupported mode).
    if C_DamageMeter and EDM.UI then
        local duration = self.combatStartTime and (GetTime() - self.combatStartTime) or 1
        EDM.UI:UpdateFromDamageMeter(duration)
    elseif EDM.UI then
        EDM.UI:UpdateAll()
    end

    -- Update graph: collect data even when hidden (so opening mid-combat shows history),
    -- but only redraw when visible
    if EDM.Graph then
        -- Auto-initialize graph frame if graph is enabled but frame hasn't been created yet
        if not EDM.Graph.frame and EDM.db and EDM.db.profile.graph and EDM.db.profile.graph.enabled then
            local parent = UIParent
            if EDM.UI and EDM.UI.instances then
                for _, inst in pairs(EDM.UI.instances) do
                    if inst and inst.frame then parent = inst.frame; break end
                end
            end
            pcall(EDM.Graph.Initialize, EDM.Graph, parent)
        end
        if EDM.Graph.frame then
            -- SafeCall, not a bare pcall: a throw here must reach /edm diag
            Utils.SafeCall(EDM.Graph.Update, EDM.Graph)
        end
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
-- Leaving combat yourself does not always end the fight. Like the reference:
-- not while a boss encounter runs, not while the arena match is still on, not
-- in a battleground while the group still fights, and not in a dungeon or raid
-- while you lie dead and the group still fights. Ending there split one pull
-- into several fights and hid the window while the group was still fighting.
local function groupStillFighting()
    local function fighting(unit)
        local ok, v = pcall(UnitAffectingCombat, unit)
        if not ok or (issecretvalue and issecretvalue(v)) then return false end
        return v and true or false
    end
    if fighting("player") then return true end
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    if IsInRaid and IsInRaid() then
        for i = 1, n do if fighting("raid" .. i) then return true end end
    elseif IsInGroup and IsInGroup() then
        for i = 1, n - 1 do if fighting("party" .. i) then return true end end
    end
    return false
end

function Core:ShouldHoldCombatEnd()
    if self.encounterInProgress then return true end
    local _, instanceType = GetInstanceInfo()
    if instanceType == "arena" then
        if C_PvP and C_PvP.IsMatchComplete then
            local ok, done = pcall(C_PvP.IsMatchComplete)
            if ok and done == false then return true end
        end
    elseif instanceType == "pvp" then
        if groupStillFighting() then return true end
    elseif instanceType == "raid" or instanceType == "party" then
        local ok, dead = pcall(UnitIsDeadOrGhost, "player")
        if ok and dead == true and groupStillFighting() then return true end
    end
    return false
end

function Core:CancelCombatEndHold()
    if self._combatEndHold then
        pcall(self._combatEndHold.Cancel, self._combatEndHold)
        self._combatEndHold = nil
    end
end

function Core:OnRegenEnabled()
    if self.inCombat and self:ShouldHoldCombatEnd() then
        if not self._combatEndHold then
            -- Twice a second, like the reference, until the fight is over.
            self._combatEndHold = C_Timer.NewTicker(0.5, function()
                if not Core.inCombat then Core:CancelCombatEndHold(); return end
                if InCombatLockdown and InCombatLockdown() then return end
                if not Core:ShouldHoldCombatEnd() then
                    Core:CancelCombatEndHold()
                    Core:OnCombatEnd()
                end
            end)
        end
        return
    end
    self:CancelCombatEndHold()
    self:OnCombatEnd()
end

function Core:OnCombatStart()
    -- Back in combat while the end of the fight was held: it is the same fight.
    if self._combatEndHold and self.inCombat then
        self:CancelCombatEndHold()
        return
    end
    self.inCombat = true
    self.combatStartTime = GetTime()
    self.sessionThisCombat = nil
    self.sessionAtCombatStart = self:GetLatestSessionId()


    -- Auto-switch display mode based on role (like other meters)
    if self.db and self.db.profile and self.db.profile.display and self.db.profile.display.autoSwitchRole then
        self:AutoSwitchByRole()
    end

    -- Cancel any pending segment timeout
    if self.segmentTimeoutTimer then
        self:CancelTimer(self.segmentTimeoutTimer)
        self.segmentTimeoutTimer = nil
    end

    -- Check if we should reset on new combat (configurable)
    local combatCfg = self.db and self.db.profile and self.db.profile.combat
    local resetPerCombat = combatCfg and combatCfg.resetOnCombat
    local combatTimeout = combatCfg and combatCfg.combatTimeout or 3
    local segment = DB.Data.currentSegment

    -- Reset current segment on new combat if setting is enabled
    -- OR if there's no segment yet
    -- Overall is never reset here - only by user action
    -- Never split while a boss encounter is in progress.
    if (resetPerCombat or not segment) and not self.encounterInProgress then
        -- Check if enough time has passed since last combat (avoid micro-resets from multi-phase fights)
        local timeSinceLastCombat = segment and segment.lastCombatEnd and (GetTime() - segment.lastCombatEnd) or 999
        if timeSinceLastCombat > combatTimeout or not segment then
            DB:StartNewCurrentSegment()
            segment = DB.Data.currentSegment
            Utils.DebugCat("COMBAT", "Started - New segment (gap:", string.format("%.1fs)", timeSinceLastCombat))
        end
    end

    if segment then
        segment.inCombat = true
        -- Never re-stamp a closed fight, and never with the original pull time.
        -- Combat routinely re-engages on leftovers right after ENCOUNTER_END;
        -- stamping the old start made the next combat end add the whole fight
        -- a second time, which halved everyone's DPS at the kill.
        if not segment.bIsClosed and not segment.combatStartTime then
            segment.combatStartTime = GetTime()
        end
        -- Only update start time if this is a fresh segment
        if not segment.startTime or segment.startTime == 0 then
            segment.startTime = self.combatStartTime
        end
        -- Track enemy/target name for segment label (like other meters)
        -- Use safeString() to avoid taint errors from secret string comparisons
        local enemyStr = safeString(segment.enemy)
        if not enemyStr then
            -- Try current target first
            local targetName = UnitName("target")
            if targetName and UnitCanAttack("player", "target") then
                segment.enemy = safeString(targetName)
            else
                -- Try focus target
                local focusName = UnitName("focus")
                if focusName and UnitCanAttack("player", "focus") then
                    segment.enemy = safeString(focusName)
                else
                    -- Try target of target (if tanking/healing)
                    local totName = UnitName("targettarget")
                    if totName and UnitCanAttack("player", "targettarget") then
                        segment.enemy = safeString(totName)
                    end
                end
            end
        end
        -- Delayed retry: try again after 1s in case target wasn't set yet
        enemyStr = safeString(segment.enemy)
        if not enemyStr then
            local segRef = segment
            C_Timer.After(1.0, function()
                if segRef and not safeString(segRef.enemy) then
                    local tgt = UnitName("target")
                    if tgt and UnitCanAttack("player", "target") then
                        segRef.enemy = safeString(tgt)
                    end
                end
            end)
        end
    end

    -- Update window visibility (auto-show, fade restore, etc.)
    self:UpdateVisibility(true)
end

-- Sync C_DamageMeter data into Database segment.
-- After combat ends, Secret Values become plain numbers and can be read.
-- This populates the segment actors so data persists for viewing after combat.
-- In PvP, also caches specIconID → GUID mappings for tooltip resolution.
function Core:SyncFromDamageMeter(segment)
    if not segment then return end
    if not C_DamageMeter or not C_DamageMeter.GetCombatSessionFromType then return end

    local SESSION_CURRENT = Enum and Enum.DamageMeterSessionType and Enum.DamageMeterSessionType.Current or 1
    local SESSION_OVERALL = Enum and Enum.DamageMeterSessionType and Enum.DamageMeterSessionType.Overall or 0

    -- DamageMeterType enum values
    local DMT = Enum and Enum.DamageMeterType or {}
    local TYPES = {}
    TYPES[#TYPES+1] = { enum = DMT.DamageDone or 0, field = "damage" }
    TYPES[#TYPES+1] = { enum = DMT.HealingDone or 2, field = "healing" }
    if DMT.DamageTaken ~= nil then TYPES[#TYPES+1] = { enum = DMT.DamageTaken, field = "damageTaken" } end
    if DMT.Absorbs ~= nil then TYPES[#TYPES+1] = { enum = DMT.Absorbs, field = "absorbs" } end
    if DMT.Interrupts ~= nil then TYPES[#TYPES+1] = { enum = DMT.Interrupts, field = "interrupts" } end
    if DMT.Dispels ~= nil then TYPES[#TYPES+1] = { enum = DMT.Dispels, field = "dispels" } end

    -- Helper: extract a plain number from a potentially SecretValue field
    local function extractPlainNum(val)
        if val == nil then return nil end
        if issecretvalue(val) then return nil end
        local ok, n = pcall(tonumber, tostring(val))
        if ok and n and n >= 0 then return n end
        return nil
    end

    -- Helper: extract a plain string from a potentially SecretValue field
    local function extractPlainStr(val)
        if val == nil then return nil end
        if issecretvalue(val) then return nil end
        local ok, s = pcall(tostring, val)
        return ok and s or nil
    end

    -- Sync a list of combat types into a target segment
    -- `sessionType` is the meter session the segment mirrors. The overall
    -- segment used to be filled from the CURRENT session too, which replaced
    -- the whole run with the last fight: the browser's "Overall" chip showed
    -- one pull while the meter window showed the lot.
    --
    -- `sessionId` is that fight's own session: the game clears Current soon
    -- after combat, and without this a fight that ended first came out empty.
    --
    -- A session whose amounts or names are still secret is not used at all: the
    -- sync zeroes the field first and only adds readable amounts, so a still
    -- secret session wiped the fight to nothing. The fight is synced again once
    -- its session is readable (WaitForSecretValueDrop).
    local function usable(session)
        if not session or Utils.IsUnreadableTable(session) then return nil end
        local sources = session.combatSources
        if not sources or Utils.IsUnreadableTable(sources) or #sources == 0 then return nil end
        if issecretvalue then
            for _, src in ipairs(sources) do
                if issecretvalue(src.totalAmount) or issecretvalue(src.name) then return nil end
            end
        end
        return session
    end
    -- The fight's own session id first, like the reference reads a stored fight
    -- by its id. "Current" is only asked when the caller allows it: a late sync
    -- ran after the next pull had started, and "Current" then was that next fight.
    local function syncIntoSegment(targetSegment, sessionType, sessionId)
        local gotData = false
        for _, t in ipairs(TYPES) do
            local session
            if sessionId and C_DamageMeter.GetCombatSessionFromID then
                local ok2, res2 = pcall(C_DamageMeter.GetCombatSessionFromID, sessionId, t.enum)
                session = ok2 and usable(res2) or nil
            end
            if not session and sessionType then
                local ok, res = pcall(C_DamageMeter.GetCombatSessionFromType, sessionType, t.enum)
                session = ok and usable(res) or nil
            end
            if session then
                gotData = true
                for _, actor in pairs(targetSegment.actors) do
                    actor[t.field] = 0
                end
                for _, src in ipairs(session.combatSources) do
                    local guid = extractPlainStr(src.sourceGUID)
                    local name = extractPlainStr(src.name)
                    local class = extractPlainStr(src.classFilename) or "UNKNOWN"

                    -- Cache specIconID → GUID (like other meters a GUID cache)
                    if guid and src.specIconID and EDM.Parser and EDM.Parser.CacheSpecIcon then
                        EDM.Parser:CacheSpecIcon(src.specIconID, guid)
                    end

                    -- If GUID is still secret but name is readable, try unit-based lookup
                    if not guid and name then
                        local pGUID = UnitGUID("player")
                        local pName = UnitName("player")
                        if pName and name == pName then
                            guid = pGUID
                        else
                            -- Try group/arena unit lookup
                            guid = self:FindGUIDByName(name)
                        end
                    end

                    if guid and name then
                        local plainNum = extractPlainNum(src.totalAmount)
                        if plainNum and plainNum > 0 then
                            local actor = DB:GetActor(targetSegment, guid, name, class)
                            if actor then
                                actor[t.field] = (actor[t.field] or 0) + plainNum
                            end
                        end
                    end
                end
            end
        end
        if gotData then
            targetSegment.totalDamage = 0
            targetSegment.totalHealing = 0
            targetSegment.totalAbsorbs = 0
            for _, actor in pairs(targetSegment.actors) do
                targetSegment.totalDamage = targetSegment.totalDamage + (actor.damage or 0)
                targetSegment.totalHealing = targetSegment.totalHealing + (actor.healing or 0)
                targetSegment.totalAbsorbs = targetSegment.totalAbsorbs + (actor.absorbs or 0)
            end
        end
        return gotData
    end

    -- Sync into the fight. "Current" only while it is still this fight: the
    -- newest segment, and no newer session than its own has started.
    local id = segment.blzSessionId
    local latest = self:GetLatestSessionId()
    local currentIsThisFight = segment == DB.Data.currentSegment and (id == nil or latest == nil or id == latest)
    local gotData = syncIntoSegment(segment, currentIsThisFight and SESSION_CURRENT or nil, id)

    -- Also sync into overall segment
    if DB.Data.overallSegment then
        syncIntoSegment(DB.Data.overallSegment, SESSION_OVERALL)
    end

    local sDmg = tonumber(tostring(segment.totalDamage or 0)) or 0
    local sHeal = tonumber(tostring(segment.totalHealing or 0)) or 0
    Utils.DebugCat("DATA", "Synced C_DamageMeter -> segment: dmg=" .. sDmg .. " heal=" .. sHeal .. " players=" .. Utils.TableCount(segment.players or {}))
end

-- Try to find a GUID by player name via unit frames (group, arena, nameplates)
function Core:FindGUIDByName(targetName)
    if not targetName then return nil end

    -- Check group members
    local groupType = IsInRaid() and "raid" or "party"
    local groupCount = GetNumGroupMembers() or 0
    for i = 1, groupCount do
        local unit = groupType .. i
        local name = UnitName(unit)
        if name and name == targetName then
            return UnitGUID(unit)
        end
    end

    -- Check arena opponents
    for i = 1, 5 do
        local unit = "arena" .. i
        local ok, name = pcall(UnitName, unit)
        if ok and name and name == targetName then
            local gok, guid = pcall(UnitGUID, unit)
            if gok and guid then return guid end
        end
    end

    -- Check nameplates
    if C_NamePlate and C_NamePlate.GetNamePlates then
        local ok, plates = pcall(C_NamePlate.GetNamePlates)
        if ok and type(plates) == "table" then
            for _, np in ipairs(plates) do
                local u = np and np.namePlateUnitToken
                if u then
                    local name = UnitName(u)
                    if name and name == targetName then
                        return UnitGUID(u)
                    end
                end
            end
        end
    end

    return nil
end

-- Combat end
function Core:OnCombatEnd()
    if not self.inCombat then return end

    self.inCombat = false


    -- Finalize duration from our combat timer (accumulate like Classic).
    -- The segment gets its OWN session start, not the Core-level one, and only
    -- while it is still open — a boss closed by ENCOUNTER_END keeps the final
    -- duration it was given there.
    local segment = DB.Data.currentSegment

    -- Which of the game's sessions this fight was. Heard during the fight, or
    -- else a session newer than the one at the pull. A fight the server opened
    -- no session for gets none, so it never shows the previous fight's numbers.
    local latest = self:GetLatestSessionId()
    if latest then self.latestBlzSessionId = latest end
    local fightSession = self.sessionThisCombat
    if not fightSession and latest and latest ~= self.sessionAtCombatStart then
        fightSession = latest
    end
    if segment and fightSession then segment.blzSessionId = fightSession end

    local combatDuration = self.combatStartTime and (GetTime() - self.combatStartTime) or 0
    if segment and not segment.bIsClosed and segment.combatStartTime then
        local segDuration = GetTime() - segment.combatStartTime
        if segDuration > 0 then
            segment.duration = (segment.duration or 0) + segDuration
        end
    end

    -- Also accumulate duration for overall segment
    if DB.Data.overallSegment and combatDuration > 0 then
        DB.Data.overallSegment.duration = (DB.Data.overallSegment.duration or 0) + combatDuration
    end

    if segment then
        segment.inCombat = false
        segment.lastCombatEnd = GetTime()
        segment.combatStartTime = nil  -- Stop live duration counter
        segment.endTime = segment.endTime or GetTime()

        -- Last chance to capture enemy name if still empty
        if not safeString(segment.enemy) then
            local targetName = UnitName("target")
            if targetName and UnitCanAttack("player", "target") then
                segment.enemy = safeString(targetName)
            end
        end

        -- Set a readable name for the segment
        local enemyName = safeString(segment.enemy)
        if enemyName then
            segment.name = enemyName
        elseif segment.bossName then
            segment.name = segment.bossName
        end
    end

    -- Invalidate bar dirty-check state on all instances
    -- (forces full re-render from Database path after combat)
    if EDM.UI then
        for _, inst in pairs(EDM.UI.instances) do
            if inst.InvalidateBarCache then
                inst:InvalidateBarCache()
            end
        end
    end

    -- Sync C_DamageMeter data into Database.
    -- In PvP (arenas/BGs), SecretValues may linger after PLAYER_REGEN_ENABLED.
    -- Use WaitForSecretValueDrop to poll until values become plain, then sync.
    if segment and C_DamageMeter then
        pcall(self.SyncFromDamageMeter, self, segment)
        -- Totals and per-spell lists have to be captured together, or the
        -- breakdown shows a different fight than the bar above it.
        pcall(self.SyncSpellBreakdown, self, segment)
    end

    -- Update UI from Database (now populated with synced data)
    if EDM.UI then
        EDM.UI:Refresh()
    end

    -- Update window visibility (auto-hide, fade, etc.)
    self:UpdateVisibility(false)

    -- Smart re-sync: poll for SecretValue resolution before final sync.
    -- In PvE this resolves immediately; in PvP it may take a few seconds.
    if segment and C_DamageMeter then
        self:WaitForSecretValueDrop(segment, function()
            pcall(Core.SyncFromDamageMeter, Core, segment)
            pcall(Core.SyncSpellBreakdown, Core, segment)
            if EDM.UI then EDM.UI:Refresh() end

            if DB.DiscardIfTooShort then
                DB:DiscardIfTooShort(segment)
            end
            if DB.SaveSegments then
                DB:SaveSegments()
            end

            Core:CheckPersonalRecord(segment)
        end)
    end
end

-- After a fight: sync it once more as soon as its own session is readable.
--
-- Built like the reference's wait list: every fight waits on its own, a ticker
-- checks once a second, it pauses while the player is in combat and has no time
-- limit. The old version waited for one fight at most nine seconds and dropped
-- it at the next pull. In a dungeon or arena the values stay secret longer than
-- that, so the last sync ran on secret data, and in chain pulls the fight
-- before never got its final numbers at all.
Core._secretWait = Core._secretWait or {}   -- { [segment] = callback }

function Core:CancelSecretWait()
    if self._secretDropTicker then
        pcall(self._secretDropTicker.Cancel, self._secretDropTicker)
        self._secretDropTicker = nil
    end
    wipe(self._secretWait)
end

-- Combat lockdown or the game's combat restriction: nothing is readable yet.
local function stillInCombatRestriction()
    if InCombatLockdown and InCombatLockdown() then return true end
    if C_RestrictedActions and C_RestrictedActions.GetAddOnRestrictionState and Enum and Enum.AddOnRestrictionType then
        local ok, state = pcall(C_RestrictedActions.GetAddOnRestrictionState, Enum.AddOnRestrictionType.Combat)
        if ok and type(state) == "number" and state > 0 then return true end
    end
    return false
end

function Core:WaitForSecretValueDrop(segment, callback)
    if not segment or not callback then return end
    self._secretWait[segment] = callback

    local function tick()
        if Core.inCombat or stillInCombatRestriction() then return end
        for seg, cb in pairs(Core._secretWait) do
            if not Core:IsSessionStillSecret(seg) then
                Core._secretWait[seg] = nil
                local ok, err = pcall(cb)
                if not ok then Utils.LogError("SYNC", "late sync: " .. tostring(err)) end
            end
        end
        if not next(Core._secretWait) and Core._secretDropTicker then
            Core._secretDropTicker:Cancel()
            Core._secretDropTicker = nil
        end
    end

    tick()
    if next(self._secretWait) and not self._secretDropTicker then
        self._secretDropTicker = C_Timer.NewTicker(1, tick)
    end
end

-- Is this fight's session (any meter type) still handing out secrets? Without a
-- session id of its own, the current session is asked while it is still this
-- fight. A session that cannot be read at all counts as not secret: then there
-- is nothing to wait for, and the sync simply finds nothing.
function Core:IsSessionStillSecret(segment)
    if not C_DamageMeter or not issecretvalue then return false end
    local SESSION_CURRENT = Enum and Enum.DamageMeterSessionType and Enum.DamageMeterSessionType.Current or 1
    local DMT = Enum and Enum.DamageMeterType or {}
    local types = { DMT.DamageDone or 0, DMT.HealingDone or 2 }
    if DMT.DamageTaken ~= nil then types[#types + 1] = DMT.DamageTaken end
    if DMT.Absorbs ~= nil then types[#types + 1] = DMT.Absorbs end

    local id = segment and segment.blzSessionId
    if not id and segment and segment ~= DB.Data.currentSegment then return false end

    for _, meterType in ipairs(types) do
        local ok, session
        if id and C_DamageMeter.GetCombatSessionFromID then
            ok, session = pcall(C_DamageMeter.GetCombatSessionFromID, id, meterType)
        elseif C_DamageMeter.GetCombatSessionFromType then
            ok, session = pcall(C_DamageMeter.GetCombatSessionFromType, SESSION_CURRENT, meterType)
        end
        if ok and session and not Utils.IsUnreadableTable(session) then
            local sources = session.combatSources
            if sources and not Utils.IsUnreadableTable(sources) then
                for _, src in ipairs(sources) do
                    if issecretvalue(src.totalAmount) or issecretvalue(src.name) then return true end
                end
            end
        end
    end
    return false
end

-- Track best player-DPS across the lifetime of the profile. Plays the
-- new_record sound the first time the current segment beats it (skips
-- the very first combat so we don't ding on the initial baseline).
function Core:CheckPersonalRecord(segment)
    if not segment or not segment.actors then return end
    if not self.db or not self.db.profile then return end
    local playerName = UnitName("player")
    local actor
    for _, a in pairs(segment.actors) do
        if a and a.name == playerName then actor = a; break end
    end
    if not actor then return end
    local dur = segment.duration or 0
    if dur < 5 then return end
    local dps = (actor.damage or 0) / dur
    if dps <= 0 then return end

    self.db.profile.records = self.db.profile.records or {}
    local prev = self.db.profile.records.bestDPS or 0
    if dps > prev then
        self.db.profile.records.bestDPS = dps
        -- (Sound cue on personal record was removed; we still track the
        -- best DPS in profile.records.bestDPS for future use.)
    end
end

-- Update window visibility based on settings
function Core:UpdateVisibility(inCombat)
    if not EDM.UI then return end
    if EDM.UI.ApplyClickThrough then EDM.UI:ApplyClickThrough(inCombat) end

    local vis = self.db and self.db.profile and self.db.profile.visibility
    if not vis then return end

    local frame = EDM.UI.mainFrame
    if not frame then return end
    local wasShown = frame:IsShown()

    -- Check if any visibility restriction applies
    local isRestricted = false

    -- Show only in group check
    if vis.showOnlyInGroup and not IsInGroup() then
        isRestricted = true
    end

    -- Show only in instance check
    if vis.showOnlyInInstance then
        local inInstance = IsInInstance()
        if not inInstance then
            isRestricted = true
        end
    end

    -- Hide in PvP check
    if vis.hideInPvP then
        local instanceType = select(2, IsInInstance())
        if instanceType == "pvp" or instanceType == "arena" then
            isRestricted = true
        end
    end

    -- Apply restriction if any
    if isRestricted then
        self:HideWindow()
        return
    end

    -- Handle combat-based visibility
    if inCombat then
        -- Hide in combat (opposite of autoShow — for threatmeter overlay use case)
        if vis.hideInCombat and wasShown then
            self:HideWindow()
            return
        end
        -- Auto-show on combat start
        if vis.autoShow and not wasShown then
            self:ShowWindow()
        end
        -- Apply in-combat alpha (separate combat alpha OR restore full opacity)
        if frame:IsShown() then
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
        -- Auto-hide after combat ends
        if vis.autoHide and wasShown then
            -- Delay to let players see final results
            C_Timer.After(3, function()
                if not self.inCombat and frame:IsShown() and vis.autoHide then
                    self:HideWindow()
                end
            end)
        end
        -- Apply out-of-combat alpha
        if frame:IsShown() and not vis.autoHide then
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
        -- Keep the fight history on disk: this reset is automatic, and losing
        -- previous sessions' fights for walking into a dungeon is not
        -- something the player asked for. Only /edm reset clears everything.
        self:Reset(true)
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
    Utils.DebugCat("COMBAT", "Encounter started:", encounterName, "Difficulty:", difficultyID)

    -- Mark the encounter active so combat dropping/re-engaging mid-fight (RP at
    -- 0%, multi-phase) doesn't split it into a new segment.
    self.encounterInProgress = true

    -- Create a boss segment (use safeString to avoid taint from secret values)
    local bossInfo = {
        id = encounterID,
        name = safeString(encounterName) or "Boss",
        difficultyId = difficultyID,
        groupSize = groupSize,
    }

    local safeName = safeString(encounterName) or "Boss"
    local segment = DB:NewSegment(safeName, C.SEGMENT_TYPE.BOSS, bossInfo)
    if segment then
        segment.enemy = safeName
        if self.inCombat then
            segment.combatStartTime = GetTime()
            segment.startTime = segment.startTime or GetTime()
            segment.inCombat = true
        end
    end
end

-- Encounter end
function Core:OnEncounterEnd(event, encounterID, encounterName, difficultyID, groupSize, success)
    Utils.DebugCat("COMBAT", "Encounter ended:", safeString(encounterName) or "?", "Success:", success)

    self.encounterInProgress = false

    local won = (success == 1)

    local segment = DB.Data.currentSegment
    if segment then
        segment.success = won
        -- Ensure boss name is stored for history display
        local safeName = safeString(encounterName)
        if safeName then
            segment.bossName = safeName
            segment.enemy = safeString(segment.enemy) or safeName
        end
        DB:EndSegment(won)
    end

    -- Kill or wipe gets its own cue, so the outcome is audible before you
    -- look at the screen.
    if EDM.Sounds and EDM.Sounds.EncounterEnd then
        pcall(EDM.Sounds.EncounterEnd, EDM.Sounds, won)
    end

    -- Save fight history after encounter
    if DB.SaveSegments then
        DB:SaveSegments()
    end

    -- Keep the just-killed boss segment on screen (don't create an empty one).
    -- The next pull starts a fresh segment in OnCombatStart.
end

-- Zone changed
function Core:OnZoneChanged()
    local instance = Utils.GetInstanceInfo()
    Utils.DebugCat("CORE", "Zone changed:", instance.name, "Type:", instance.type)

    -- Safety: clear the encounter flag if ENCOUNTER_END never fired.
    self.encounterInProgress = false

    -- Check if we should auto-reset for new instance
    C_Timer.After(1, function()
        self:CheckGroupChange()
        self:CheckVisibilityConditions()
    end)
end

-- Logout / reload: flush everything (including the current fight) so nothing
-- visible is lost across the reload.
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
    -- Stamped on the way out and read on the way back in. If this is missing
    -- at login, nothing this addon wrote last session survived, and no amount
    -- of fixing the window code will help -- see the diagnostic line.
    if self.db and self.db.sv then self.db.sv._savedAt = time() end
    if DB.SaveSegments then DB:SaveSegments(true) end
end

-- Player entering world
function Core:OnPlayerEnteringWorld(event, isInitialLogin, isReloadingUi)
    if isInitialLogin or isReloadingUi then
        Utils.Debug("Player entering world")

        -- Load saved fight history from previous session
        -- (Don't full-reset — preserve history across login/reload)
        DB.Data.overallSegment = DB.CreateSegment(C.SEGMENT_TYPE.OVERALL, "Overall")

        -- Clear the initial empty segment from DB:Initialize()
        DB.Data.segments = {}
        DB.Data.currentSegment = nil

        -- Load saved segments from SavedVariables
        local loaded = 0
        if DB.LoadSegments then
            loaded = DB:LoadSegments() or 0
        end

        -- Always create a fresh current segment for the new session
        DB:StartNewCurrentSegment()

        Utils.Debug("Loaded " .. loaded .. " saved segments from history")

        -- Initialize tracking state
        local instance = Utils.GetInstanceInfo()
        self.lastInstanceName = instance.name
        self.lastGroupType = self:GetGroupType()

        -- Refresh UI
        if EDM.UI then
            C_Timer.After(1, function()
                EDM.UI:Refresh()
            end)
        end
    else
        -- Zone change / loading screen (not login/reload)
        -- Save current fight history before changing zones
        if DB.SaveSegments then
            DB:SaveSegments()
        end

        -- Create new current segment but keep history
        DB:StartNewCurrentSegment()
        -- Reset overall for new zone (overall is per-zone/instance, not persistent)
        DB.Data.overallSegment = DB.CreateSegment(C.SEGMENT_TYPE.OVERALL, "Overall")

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

-- Combat log event handler — dispatches to Parser:OnCombatLogEvent().
-- On Retail 12.0, CLEU still works in PvE (only PvP restricts it).
-- Parser_Classic.lua provides the real handler; Parser_Retail.lua intentionally
-- does NOT overwrite it, so the database gets populated with PvE data.
function Core:OnCombatLogEvent(event)
    if not self.initialized then return end
    if EDM.Parser then
        EDM.Parser:OnCombatLogEvent()
    end
end

-- WoW 12.0 Midnight: encounter state changed handler
function Core:OnEncounterStateChanged(event, ...)
    Utils.Debug("Encounter state changed:", ...)
    -- Use C_InstanceEncounter if available for better encounter tracking
    if C_InstanceEncounter and C_InstanceEncounter.IsEncounterInProgress then
        local inEncounter = C_InstanceEncounter.IsEncounterInProgress()
        Utils.Debug("Encounter in progress:", inEncounter)
    end
end

-- C_DamageMeter event handlers - trigger UI update on data change.
-- Always try C_DamageMeter first (like other meters the data-source check).
-- UpdateFromDamageMeter has built-in fallback to Database if C_DamageMeter has no data.
-- These only keep the session id. They fire for every meter type on every
-- update, so drawing from here would redraw far more often than the update
-- ticker does, which already draws at the refresh rate the user chose.
function Core:OnDamageMeterSessionUpdated(event, ...)
    local _, sessionId = ...
    if sessionId == nil or (issecretvalue and issecretvalue(sessionId)) then return end
    if sessionId <= 0 then return end
    -- The session this fight writes into. The segment is matched to it when
    -- combat ends; an update arriving out of combat belongs to the last one.
    if self.inCombat then self.sessionThisCombat = sessionId end
    if not self.latestBlzSessionId or sessionId > self.latestBlzSessionId then
        self.latestBlzSessionId = sessionId
        Utils.DebugCat("DATA", "New Blizzard session ID tracked:", sessionId)
    end
end

function Core:OnDamageMeterCurrentUpdated(event, ...)
    local latest = self:GetLatestSessionId()
    if latest then self.latestBlzSessionId = latest end
end

-- Not a reason to drop our own segments: this also fires when the game or
-- another addon clears the meter, and an automatic reset here is meant to keep
-- the saved history. The reference likewise forgets only the session ids.
function Core:OnDamageMeterReset(event, ...)
    Utils.DebugCat("DATA", "C_DamageMeter reset")
    self.latestBlzSessionId = nil
    self.sessionThisCombat = nil
    -- Those sessions are gone and their ids may be handed out again, so a kept
    -- fight must not go on pointing at one: it falls back to what it stored.
    if DB and DB.Data and DB.Data.segments then
        for _, seg in ipairs(DB.Data.segments) do seg.blzSessionId = nil end
    end
end

-- The newest session the game knows, the same way the reference gets it: the
-- last entry of the available sessions. The tracked id is the fallback.
function Core:GetLatestSessionId()
    local list = C_DamageMeter and C_DamageMeter.GetAvailableCombatSessions
    if list then
        local ok, sessions = pcall(list)
        if ok and type(sessions) == "table" and not Utils.IsUnreadableTable(sessions) then
            local last = sessions[#sessions]
            local id = last and last.sessionID
            if id ~= nil and not (issecretvalue and issecretvalue(id)) then return id end
        end
    end
    return self.latestBlzSessionId
end

-- Data flow on Retail 12.0:
--   Addons have NO combat log here (see EDM.hasCombatLog). Everything —
--   totals and per-spell breakdowns alike — comes from C_DamageMeter.
-- After combat: SyncFromDamageMeter() copies the final totals into the
-- Database, and SyncSpellBreakdown() does the same for the per-spell lists.

-- Resolve the GUID to hand to the C_DamageMeter source APIs.
--
-- Mirrors how the reference meter resolves a "serial": a plain GUID wins, then
-- the spec-icon cache, then UnitGUID("player") for the local player. A
-- SecretValue is never returned — the source APIs cannot match on one, and
-- passing it is what leaves the breakdown looking up an actor that doesn't
-- resolve, so the caller silently falls through to some other session's data.
function Core:ResolveActorGUID(actor)
    if not actor then return nil end

    local guid = actor.guid
    -- the secret test first: comparing a SecretValue with == raises
    if guid and not (issecretvalue and issecretvalue(guid)) and guid ~= "Unknown" then
        return guid
    end

    -- Cached by spec icon from the live render path.
    if actor.specIconID and EDM.Parser and EDM.Parser.GetGUIDFromSpecIcon then
        local cached = EDM.Parser:GetGUIDFromSpecIcon(actor.specIconID)
        if cached and not (issecretvalue and issecretvalue(cached)) then return cached end
    end

    -- Local player: always resolvable, even when the session hid the GUID.
    -- A secret name cannot be compared (== raises); the flag is the answer then.
    local playerName = UnitName("player")
    local nm = actor.name
    local nameIsMine = playerName and nm ~= nil
        and not (issecretvalue and issecretvalue(nm)) and nm == playerName
    if actor.isLocalPlayer or nameIsMine then
        local pGUID = UnitGUID("player")
        if pGUID and not (issecretvalue and issecretvalue(pGUID)) then return pGUID end
    end

    return nil
end

-- Copy the per-spell breakdown from C_DamageMeter into an actor's abilities.
-- Uses GetCombatSessionSourceFromType which returns per-spell data (combatSpells).
function Core:FetchSpellBreakdown(actor, sessionId)
    if not C_DamageMeter or not C_DamageMeter.GetCombatSessionSourceFromType then return false end
    if not actor then return false end

    local DB = EDM.Database
    if not DB then return false end

    local Utils = EDM.Utils
    local SESSION_CURRENT = Enum and Enum.DamageMeterSessionType and Enum.DamageMeterSessionType.Current or 1
    local TYPE_DAMAGE     = Enum and Enum.DamageMeterType and Enum.DamageMeterType.DamageDone or 0
    local TYPE_HEALING    = Enum and Enum.DamageMeterType and Enum.DamageMeterType.HealingDone or 2
    local TYPE_ABSORBS    = Enum and Enum.DamageMeterType and Enum.DamageMeterType.Absorbs or 4

    local guid = self:ResolveActorGUID(actor)
    if not guid then return false end
    local found = false
    local segmentSession = sessionId or self.latestBlzSessionId

    -- Helper: sync spell list from a source into the actor's abilities table
    local function syncSpells(sourceData, field)
        if not sourceData or not sourceData.combatSpells then return end
        for _, spell in ipairs(sourceData.combatSpells) do
            local spellID = safeNumber(spell.spellID)
            local amount = safeNumber(spell.totalAmount)
            local perSec = safeNumber(spell.amountPerSecond)

            if spellID > 0 and amount > 0 then
                local spellInfo = Utils.GetSpellInfo(spellID)
                local spellName = (spellInfo and spellInfo.name) or safeString(spell.creatureName) or ("Spell " .. spellID)
                local spellIcon = spellInfo and (spellInfo.iconID or spellInfo.icon)

                local ability = DB:GetAbility(actor, spellID, spellName, spellIcon)
                if ability then
                    -- C_DamageMeter provides cumulative totals - replace
                    ability[field] = amount
                    ability.name = spellName
                    if spellIcon then ability.icon = spellIcon end
                    -- Store per-second value for display
                    ability[field .. "PerSec"] = perSec
                    found = true
                end
            end
        end
    end

    -- The fight's own session when it is known, "Current" only without one: a
    -- late sync ran after the next pull had started, and "Current" then held
    -- the next fight's spells.
    local function fetch(meterType)
        if sessionId and C_DamageMeter.GetCombatSessionSourceFromID then
            local ok2, data2 = pcall(C_DamageMeter.GetCombatSessionSourceFromID, sessionId, meterType, guid, nil)
            if ok2 and data2 and data2.combatSpells and #data2.combatSpells > 0 then return data2 end
            return nil
        end
        local ok, data = pcall(C_DamageMeter.GetCombatSessionSourceFromType, SESSION_CURRENT, meterType, guid, nil)
        if ok and data and data.combatSpells and #data.combatSpells > 0 then return data end
        if segmentSession and C_DamageMeter.GetCombatSessionSourceFromID then
            local ok2, data2 = pcall(C_DamageMeter.GetCombatSessionSourceFromID, segmentSession, meterType, guid, nil)
            if ok2 and data2 and data2.combatSpells and #data2.combatSpells > 0 then return data2 end
        end
        return nil
    end

    syncSpells(fetch(TYPE_DAMAGE),  "damage")
    syncSpells(fetch(TYPE_HEALING), "healing")
    syncSpells(fetch(TYPE_ABSORBS), "absorbs")

    return found
end

-- Dump what C_DamageMeter actually returns right now.
--
-- The bars go through GetCombatSessionFromType and render nothing when
-- combatSources comes back empty, at which point the window falls back to the
-- database and shows its empty state. Which of those two is happening cannot
-- be told apart from the outside, hence this.
function Core:PrintDamageMeterState()
    if not C_DamageMeter then
        self:Print("C_DamageMeter is not available on this client.")
        return
    end

    local DST = Enum and Enum.DamageMeterSessionType or {}
    local DMT = Enum and Enum.DamageMeterType or {}
    local sessions = {
        { name = "Overall", id = DST.Overall or 0 },
        { name = "Current", id = DST.Current or 1 },
    }
    local types = {
        { name = "DamageDone",  id = DMT.DamageDone or 0 },
        { name = "HealingDone", id = DMT.HealingDone or 2 },
    }

    self:Print(("client: interface %s | forever=%s | meter path=%s | core ready=%s | timer=%s"):format(
        tostring(select(4, GetBuildInfo())), tostring(EDM.isForever or false),
        tostring(EDM.useMeterAPI or false), tostring(self.initialized or false),
        tostring(self.updateTicker ~= nil)))
    if C_CVar and C_CVar.GetCVar then
        local ok, v = pcall(C_CVar.GetCVar, "damageMeterEnabled")
        self:Print("damageMeterEnabled: " .. (ok and tostring(v) or "call failed"))
    end
    if C_DamageMeter.IsDamageMeterAvailable then
        local ok, avail, reason = pcall(C_DamageMeter.IsDamageMeterAvailable)
        self:Print("IsDamageMeterAvailable: " .. (ok and (tostring(avail) .. " " .. tostring(reason or "")) or "call failed"))
    end
    self:Print("inCombat: " .. tostring(self.inCombat)
        .. " | lockdown: " .. tostring(InCombatLockdown())
        .. " | latestSessionId: " .. tostring(self.latestBlzSessionId))
    if C_DamageMeter.GetAvailableCombatSessions then
        local ok, list = pcall(function() return #C_DamageMeter.GetAvailableCombatSessions() end)
        self:Print("available sessions: " .. (ok and tostring(list) or ("read failed: " .. tostring(list))))
    end
    if EDM.UI and EDM.UI.instances then
        for id, inst in pairs(EDM.UI.instances) do
            self:Print(("window %s: mode=%s segment=%s bars=%s shown=%s"):format(
                tostring(id), tostring(inst.mode), tostring(inst.segmentIndex), tostring(inst.barCount),
                tostring(inst.frame and inst.frame:IsShown())))
        end
    end

    for _, s in ipairs(sessions) do
        for _, t in ipairs(types) do
            -- Guarded as a whole: on a table that refuses to be read, that answer
            -- is the one this command exists to give.
            local ok, line = pcall(function()
                local session = C_DamageMeter.GetCombatSessionFromType(s.id, t.id)
                if not session then return "no session" end
                local notes = ""
                if issecrettable and issecrettable(session) then notes = notes .. " (session flagged secret)" end
                local sources = session.combatSources
                if sources and issecrettable and issecrettable(sources) then notes = notes .. " (sources flagged secret)" end
                if issecretvalue and sources and sources[1] and issecretvalue(sources[1].name) then
                    notes = notes .. " (secret names)"
                end
                return ("sources=%s dur=%s total=%s%s"):format(
                    tostring(sources and #sources or -1),
                    tostring(Utils.ResolveNumber(session.durationSeconds)),
                    tostring(Utils.ResolveNumber(session.totalAmount)),
                    notes)
            end)
            self:Print(("%s/%s: %s"):format(s.name, t.name, ok and tostring(line) or ("READ FAILED: " .. tostring(line))))
        end
    end

    local log = Utils._errorLog
    if log and #log > 0 then
        for i = math.max(1, #log - 2), #log do
            self:Print(("error %s [%s]: %s"):format(tostring(log[i].time), tostring(log[i].system), tostring(log[i].msg)))
        end
    end

    local DBData = EDM.Database and EDM.Database.Data
    local seg = DBData and DBData.currentSegment
    local n = 0
    if seg and seg.actors then for _ in pairs(seg.actors) do n = n + 1 end end
    self:Print("Database currentSegment actors: " .. tostring(n))
end

-- Snapshot the per-spell breakdown for every actor in a segment.
--
-- This is the entry point the detail window and the combat-end handler call.
-- Without it nothing ever writes actor.abilities on this client, so every
-- spell list falls back to a single live API query at the moment the user
-- clicks — which is why a breakdown could show two lingering spells from a
-- stale session instead of the whole fight.
function Core:SyncSpellBreakdown(segment)
    if not segment or not segment.actors then return end
    if not C_DamageMeter or not C_DamageMeter.GetCombatSessionSourceFromType then return end
    for _, actor in pairs(segment.actors) do
        pcall(self.FetchSpellBreakdown, self, actor, segment.blzSessionId)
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
            self:Print("|cff888888Commands: /edm diag, /edm dm, /edm errors, /edm log [n] [cat]|r")
        end
    elseif input == "diag" or input == "diagnostic" then
        Utils.PrintDiagnostic()
    elseif input == "savepos" or input == "pinpos" then
        self:PrintPinnableGeometry()
    elseif input == "dm" then
        self:PrintDamageMeterState()
    elseif input == "errors" then
        Utils.PrintErrors()
    elseif input:match("^log") then
        local rest = input:match("^log%s*(.*)$") or ""
        local count = tonumber(rest:match("(%d+)")) or 30
        local cat = rest:match("(%a+)$")
        if cat and tonumber(cat) then cat = nil end
        Utils.PrintDebugLog(count, cat)
    elseif input == "report" or input:match("^report%s") then
        self:ReportToChat(input)
    elseif input == "newwindow" or input == "new" then
        self:CreateNewWindow()
    elseif input == "deathrecap" or input == "dr" then
        if EDM.UI.DeathRecap and EDM.UI.DeathRecap.Test then
            EDM.UI.DeathRecap:Test()
        end
    elseif input == "arena" or input == "arenasummary" then
        if EDM.UI.ArenaSummary and EDM.UI.ArenaSummary.Test then
            EDM.UI.ArenaSummary:Test()
        end
    elseif input == "console" then
        -- Open Settings panel on the Debug tab (embedded console)
        if EDM.Config and EDM.Config.ShowQuickPanel then
            local cfg = EDM.Config
            if not cfg.quickPanel then cfg:ShowQuickPanel() -- creates + shows
            elseif not cfg.quickPanel:IsShown() then cfg:ShowQuickPanel() end
            local idx = cfg.FindTabIndex and cfg:FindTabIndex("BuildDebugTab")
            if idx then cfg:SelectTab(idx) end
        elseif EDM.DebugConsole then
            EDM.DebugConsole:Toggle()
        end
    elseif input:match("^profile") then
        self:ProfileCommand(input)
    elseif input == "help" then
        self:PrintHelp()
    elseif EDM.Tools and EDM.Tools:Handle(input) then
        -- a tool's own command (check, tools, ...)
    else
        self:Print((L["Unknown command:"] or "Unknown command:") .. " " .. input)
        self:PrintHelp()
    end
end

-- Profile management commands
function Core:ProfileCommand(input)
    local args = input:match("^profile%s*(.*)$") or ""
    local parts = {}
    for part in args:gmatch("%S+") do parts[#parts + 1] = part end

    local sub = parts[1] and parts[1]:lower() or ""

    if sub == "" or sub == "list" then
        local profiles = self.db:GetProfiles()
        local current = self.db:GetCurrentProfile()
        self:Print("Profiles (" .. #profiles .. "):")
        for _, name in ipairs(profiles) do
            local marker = (name == current) and " |cff00ff00(active)|r" or ""
            self:Print("  " .. name .. marker)
        end
    elseif sub == "use" or sub == "switch" then
        local name = parts[2]
        if not name then
            self:Print("Usage: /edm profile use <name>")
            return
        end
        local ok, err = self.db:SetProfile(name)
        if ok then
            self:Print("Switched to profile: |cff00ff00" .. name .. "|r")
        else
            self:Print("|cffff0000Error:|r " .. (err or "Unknown"))
        end
    elseif sub == "new" or sub == "create" then
        local name = parts[2]
        local copyFrom = parts[3]
        if not name then
            self:Print("Usage: /edm profile new <name> [copy-from]")
            return
        end
        local ok, err = self.db:CreateProfile(name, copyFrom)
        if ok then
            self:Print("Created profile: |cff00ff00" .. name .. "|r" .. (copyFrom and (" (copied from " .. copyFrom .. ")") or ""))
        else
            self:Print("|cffff0000Error:|r " .. (err or "Unknown"))
        end
    elseif sub == "delete" or sub == "remove" then
        local name = parts[2]
        if not name then
            self:Print("Usage: /edm profile delete <name>")
            return
        end
        local ok, err = self.db:DeleteProfile(name)
        if ok then
            self:Print("Deleted profile: |cffff8800" .. name .. "|r")
        else
            self:Print("|cffff0000Error:|r " .. (err or "Unknown"))
        end
    elseif sub == "copy" then
        local from = parts[2]
        if not from then
            self:Print("Usage: /edm profile copy <from-name>")
            return
        end
        local ok, err = self.db:CopyProfile(from)
        if ok then
            self:Print("Copied settings from |cff00ff00" .. from .. "|r to current profile")
        else
            self:Print("|cffff0000Error:|r " .. (err or "Unknown"))
        end
    elseif sub == "reset" then
        self.db:ResetProfile()
        self:Print("Profile reset to defaults")
    else
        self:Print("Profile commands:")
        self:Print("  /edm profile list - List all profiles")
        self:Print("  /edm profile use <name> - Switch to profile")
        self:Print("  /edm profile new <name> [copy-from] - Create profile")
        self:Print("  /edm profile delete <name> - Delete profile")
        self:Print("  /edm profile copy <from> - Copy from another profile")
        self:Print("  /edm profile reset - Reset current to defaults")
    end
end

-- Print help
function Core:PrintHelp()
    self:Print(L["Commands:"] or "Commands:")
    self:Print("  /edm - " .. (L["Show main window"] or "Show main window"))
    self:Print("  /edm show - " .. (L["Show main window"] or "Show main window"))
    self:Print("  /edm hide - " .. (L["Hide main window"] or "Hide main window"))
    self:Print("  /edm toggle - " .. (L["Toggle main window"] or "Toggle main window"))
    self:Print("  /edm reset - " .. (L["Reset all data"] or "Reset all data"))
    self:Print("  /edm config - " .. (L["Open configuration"] or "Open configuration"))
    self:Print("  /edm lock - " .. (L["Toggle window lock"] or "Toggle window lock"))
    self:Print("  /edm graph - " .. (L["Toggle graph window"] or "Toggle graph window"))
    self:Print("  /edm minimap - " .. (L["Toggle minimap icon"] or "Toggle minimap icon"))
    self:Print("  /edm new - " .. (L["Create new meter window"] or "Create new meter window"))
    self:Print("  /edm check - " .. (L["Group Check"] or "Group Check"))
    self:Print("  /edm tools - " .. (L["Tools"] or "Tools"))
    self:Print("  /edm report [channel] - " .. (L["Report to chat"] or "Report to chat"))
    self:Print("  /edm profile - " .. (L["Profile management"] or "Profile management"))
    self:Print("  |cff00ff00--- Debug ------|r")
    self:Print("  /edm debug - Toggle debug mode (categorised logging)")
    self:Print("  /edm diag - Run full system diagnostic scan")
    self:Print("  /edm errors - Show recent error log")
    self:Print("  /edm log [n] [cat] - Show last N debug entries (cat: CORE/COMBAT/DATA/PVP/UI/GRAPH/PARSER)")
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
    --           /edm report party window   (what the window shows)
    local channel = "SAY"
    local reportMode = "damage" -- damage, healing, own, window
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
            elseif mode == "window" or mode == "win" then
                reportMode = "window"
            end
        end

        -- Parse count
        if parts[3] then
            reportCount = tonumber(parts[3]) or 5
            reportCount = math.min(math.max(reportCount, 1), 15)
        end
    end

    -- The window the report was opened on; from the chat command the main one.
    local UIRef = EDM.UI
    if not UIRef or not UIRef.BuildReportData then
        self:Print(L["No data to report"] or "No data to report")
        return
    end
    instance = instance or UIRef:GetPrimaryInstance()
    local segment = UIRef:GetReportSegment(instance)
    local overall = instance and instance.segmentIndex == -1

    -- Helper function to send message
    local sent = 0
    local function SendMsg(msg)
        sent = sent + 1
        Utils.SendChatLine(msg, channel, channel == "WHISPER" and whisperTarget or nil, sent)
    end
    local function PrintSecret()
        local key = "The game still hides these numbers. Try again after combat."
        self:Print(L[key] or key)
    end

    -- Report own data
    if reportMode == "own" then
        local playerActor = segment and segment.actors and segment.actors[UnitGUID("player")]
        local DMT = Enum and Enum.DamageMeterType or {}
        local duration = segment and DB:GetSegmentDuration(segment) or 0

        -- The same source as the bars: the game's session first.
        local fromMeter = false
        local function Own(enumType, field)
            local state, session, secs = UIRef:ReadReportSession(instance, enumType)
            if state == "secret" then return nil end
            if state == "ok" then
                fromMeter = true
                if secs and secs > 0 then duration = secs end
                for _, s in ipairs(session.combatSources) do
                    local mine = s.isLocalPlayer
                    if not issecretvalue(mine) and mine then return tonumber(s.totalAmount) or 0 end
                end
                return 0
            end
            return playerActor and tonumber(playerActor[field]) or 0
        end
        local damage = Own(DMT.DamageDone or 0, "damage")
        local healing = Own(DMT.HealingDone or 2, "healing")
        if not damage or not healing then PrintSecret(); return end
        if not playerActor and not fromMeter or (damage == 0 and healing == 0) then
            self:Print(L["No personal data to report"] or "No personal data to report")
            return
        end
        if duration == 0 then duration = 1 end

        SendMsg(string.format("--- My Stats%s (%s) ---", overall and " Overall" or "", Utils.FormatTime(duration)))
        SendMsg(string.format("Damage: %s (%s DPS) | Healing: %s (%s HPS)",
            Utils.FormatNumber(damage),
            Utils.FormatNumber(damage / duration),
            Utils.FormatNumber(healing),
            Utils.FormatNumber(healing / duration)
        ))

        -- Top abilities
        local sortedAbilities = {}
        for _, ability in pairs(playerActor and playerActor.abilities or {}) do
            if (ability.damage or 0) > 0 then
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
        return
    end

    -- Report group data: the fight and, for "window", the mode the window shows.
    local modeLabel = reportMode == "healing" and "Healing" or "Damage"
    local psLabel = reportMode == "healing" and "HPS" or "DPS"
    if reportMode == "window" then
        local M, mode = C.DISPLAY_MODE, instance and instance.mode
        modeLabel = C.DISPLAY_MODE_NAMES[mode] or "Damage"
        if mode == M.HEALING_DONE or mode == M.HPS or mode == M.ABSORBS then
            psLabel = "HPS"
        elseif mode ~= M.DAMAGE_DONE and mode ~= M.DPS then
            psLabel = nil   -- counts, and damage taken, have no rate worth a name
        end
        modeLabel = L[modeLabel] or modeLabel
    end

    local rows, total, totalPS, duration, source = UIRef:BuildReportData(reportMode, reportCount, instance)
    if source == "secret" then PrintSecret(); return end

    if #rows == 0 then
        -- One format string per language. Gluing L["No"], the raw English
        -- mode word and L["data to report"] together produced "Nein damage
        -- Daten zum Melden": the wrong "No" (the yes/no answer beat the
        -- "none of" one), an untranslated mode, and word order no language
        -- but English can use.
        self:Print(string.format(L["No %s data to report"] or "No %s data to report",
            L[modeLabel] or modeLabel))
        return
    end

    SendMsg(string.format("--- EpicDM %s%s Report (%s) ---", overall and "Overall " or "", modeLabel, Utils.FormatTime(duration)))

    -- Rate where there is one, and the share of the whole, as the reference reports it.
    for i, row in ipairs(rows) do
        local extra = string.format("%.1f%%", total > 0 and row.value / total * 100 or 0)
        if psLabel then extra = Utils.FormatNumber(row.perSecond) .. " " .. psLabel .. ", " .. extra end
        SendMsg(string.format("%d. %s - %s (%s)", i, row.name or "Unknown", Utils.FormatNumber(row.value), extra))
    end

    -- Total line
    if psLabel then
        SendMsg(string.format("Total: %s (%s %s)", Utils.FormatNumber(total), Utils.FormatNumber(totalPS), psLabel))
    else
        SendMsg(string.format("Total: %s", Utils.FormatNumber(total)))
    end
end

-- Show chat report menu (for UI button) - using custom menu for reliable clicks
function Core:ShowReportMenu(parentFrame, instance)
    if not self.reportMenu then
        self.reportMenu = self:CreateReportMenu()
    end
    -- The report is about the window whose button was pressed, not the first one.
    self.reportInstance = instance
    local shown = instance or (EDM.UI and EDM.UI.GetPrimaryInstance and EDM.UI:GetPrimaryInstance())
    local modeName = C.DISPLAY_MODE_NAMES[shown and shown.mode] or "Damage Done"
    self.reportMenu.windowHeader:SetText("|cffffc233" .. (L[modeName] or modeName) .. "|r")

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
        return header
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

    -- What the window shows, whatever the mode; the header gets its name on opening.
    yOffset = yOffset - 4
    menu.windowHeader = CreateHeader("Window", "|cffffc233")
    CreateMenuItem("Say", "report say window 5")
    CreateMenuItem("Party", "report party window 5")
    CreateMenuItem("Raid", "report raid window 5")
    CreateMenuItem("Guild", "report guild window 5")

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

-- Toggle window (toggle all instances)
function Core:ToggleWindow()
    if not EDM.UI then return end
    -- Check if ANY instance is visible
    local anyVisible = false
    for _, inst in pairs(EDM.UI.instances) do
        if inst and inst.frame and inst.frame:IsShown() then
            anyVisible = true
            break
        end
    end
    if anyVisible then
        self:HideWindow()
    else
        self:ShowWindow()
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
    if EDM.Graph then
        if not EDM.Graph.frame then
            -- Anchor to first instance frame if available, otherwise UIParent
            local parent = UIParent
            if EDM.UI and EDM.UI.instances then
                for _, inst in pairs(EDM.UI.instances) do
                    if inst and inst.frame then parent = inst.frame; break end
                end
            end
            EDM.Graph:Initialize(parent)
        end
        if EDM.Graph.frame then
            EDM.Graph:Toggle()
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

-- Auto-switch display mode based on player's group role (like other meters)
function Core:AutoSwitchByRole()
    local role = "DAMAGER"
    if UnitGroupRolesAssigned and UnitGroupRolesAssigned("player") then
        role = UnitGroupRolesAssigned("player")
    end
    if role == "NONE" then role = "DAMAGER" end

    local targetMode
    if role == "HEALER" then
        targetMode = C.DISPLAY_MODE.HEALING_DONE
    elseif role == "TANK" then
        targetMode = C.DISPLAY_MODE.DAMAGE_TAKEN
    else
        targetMode = C.DISPLAY_MODE.DAMAGE_DONE
    end

    -- Switch all instances that are on a "switchable" mode (damage/healing/taken)
    if EDM.UI and EDM.UI.instances then
        for _, inst in pairs(EDM.UI.instances) do
            local m = inst.mode
            if m == C.DISPLAY_MODE.DAMAGE_DONE or m == C.DISPLAY_MODE.HEALING_DONE or
               m == C.DISPLAY_MODE.DAMAGE_TAKEN or m == C.DISPLAY_MODE.DPS or m == C.DISPLAY_MODE.HPS then
                if m ~= targetMode then
                    inst:SetMode(targetMode)
                    Utils.Debug("Auto-switched to " .. (targetMode or "?") .. " for role " .. role)
                end
            end
        end
    end
end

-- Reset data
---Wipe the live data.
---@param keepHistory boolean when true, the fight history saved to disk is
---       left alone. Automatic resets (new instance, new group) pass this:
---       throwing away previous sessions' fights because the player walked
---       into a dungeon is not something they asked for. Only the explicit
---       user reset clears everything.
function Core:Reset(keepHistory)
    -- Reset Blizzard's C_DamageMeter first, so our sync doesn't re-populate old data
    if C_DamageMeter and C_DamageMeter.ResetAllCombatSessions then
        local ok, err = pcall(C_DamageMeter.ResetAllCombatSessions)
        if not ok then
            -- Then the windows fill up again from the game's sessions, and the
            -- player has to be able to see why.
            Utils.LogError("RESET", "ResetAllCombatSessions: " .. tostring(err))
            self:Print("|cffff5555The game's damage meter refused the reset:|r " .. tostring(err))
        end
    end
    -- The game's sessions are gone; nothing may point at one any more. The reset
    -- event does this too, but it is not ours to rely on.
    self.latestBlzSessionId = nil
    self.sessionThisCombat = nil
    self.sessionAtCombatStart = nil
    -- Fights still waiting for a late sync are gone with the data.
    if self.CancelSecretWait then self:CancelSecretWait() end
    if self.CancelCombatEndHold then self:CancelCombatEndHold() end
    if EDM.UI and EDM.UI._sessionMemo then wipe(EDM.UI._sessionMemo) end
    self.resetTime = GetTime()
    DB:Reset()

    if not keepHistory then
        local sv = _G["EpicDamageMeterDB"]
        if sv then
            sv.fightHistory = nil
        end
    end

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

-- Cycle display mode using ordered list
function Core:CycleDisplayMode()
    local currentMode = self.db.profile.display.mode
    local order = C.DISPLAY_MODE_ORDER
    if not order or #order == 0 then return end

    -- Find current index in ordered list
    local currentIndex = 1
    for i, mode in ipairs(order) do
        if mode == currentMode then
            currentIndex = i
            break
        end
    end

    -- Next mode (wrap around)
    local nextIndex = (currentIndex % #order) + 1
    self:SetDisplayMode(order[nextIndex])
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

-- If the saved variables were not attached yet when OnInitialize ran, this
-- addon installed an empty table as the global and has been reading from it
-- ever since. Should the client attach the real one afterwards, the global
-- stops being the table we hold, and everything we know is orphaned. Watch
-- for that and take the real one over, merging anything written in the
-- meantime rather than throwing it away.
local svWatch = CreateFrame("Frame")
svWatch:RegisterEvent("ADDON_LOADED")
svWatch:RegisterEvent("PLAYER_LOGIN")
svWatch:SetScript("OnEvent", function(_, event, addonName)
    if event == "ADDON_LOADED" and addonName ~= "EpicDamageMeter" then return end
    local real = _G["EpicDamageMeterDB"]
    local db = EDM.db
    if not (real and db and db.sv) then return end
    if rawequal(real, db.sv) then return end

    -- Different table: the client replaced ours with the loaded one.
    local mine = db.sv
    for k, v in pairs(mine) do
        if real[k] == nil then real[k] = v end
    end
    db.sv = real
    local key = db._charKey
    if key then
        real.char = real.char or {}
        -- Spelled out rather than chained: `a or b and c or d` reads as
        -- `a or ((b and c) or d)`, which is right here but only by luck, and
        -- this is the line that decides whether a session's settings survive.
        local adopted = real.char[key]
        if adopted == nil and mine.char then adopted = mine.char[key] end
        real.char[key] = adopted or {}
        db.char = real.char[key]
    end
    local prof = db._activeProfile
    if prof and real.profiles and real.profiles[prof] then
        db.profile = real.profiles[prof]
    end
    EDM.db = db
    if EDM.UI and EDM.UI.RestoreAllGeometry then
        pcall(EDM.UI.RestoreAllGeometry, EDM.UI)
    end
end)

-- Fallback initialization in case AceAddon fails to call OnInitialize/OnEnable
-- This ensures the addon works even if library initialization has issues
local fallbackFrame = CreateFrame("Frame")
fallbackFrame:RegisterEvent("PLAYER_LOGIN")
fallbackFrame:SetScript("OnEvent", function(self, event)
    self:UnregisterEvent("PLAYER_LOGIN")

    -- Give AceAddon a moment to initialize first
    C_Timer.After(0.5, function()
        -- Check if initialization happened
        if not EDM.db then
            Utils.Debug("Fallback initialization triggered")
            -- Force initialize if AceAddon didn't do it
            if Core.OnInitialize and not Core.initialized then
                Core:OnInitialize()
            end
        end

        -- Check if enable happened
        if EDM.db and not Core.initialized then
            if Core.OnEnable then
                Core:OnEnable()
            end
        end
    end)
end)
