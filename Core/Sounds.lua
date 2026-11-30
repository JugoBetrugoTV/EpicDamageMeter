--[[
    EpicDamageMeter - Sounds
    Centralised sound playback. Each event maps to a slot key; the slot
    resolves to one of three sources, in priority order:

      1) LibSharedMedia sound, if the profile points at one.
      2) A custom file in Interface\AddOns\EpicDamageMeter\Sounds\<file>.ogg
         if the user has dropped one in (PlaySoundFile returns willPlay=false
         silently when the file is missing, and we fall through).
      3) A built-in Blizzard sound (FileDataID), shipped with the client.
         This is the default and works without any user-supplied audio.

    All event playback is gated by EDM.db.profile.sounds.enabled and a
    per-event toggle, so users can mute the whole module or just one event.

    Channel: "Master" so the volume follows the master slider, not SFX.
]]

local ADDON_NAME, EDM = ...
EDM.Sounds = {}
local Sounds = EDM.Sounds

local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)

-- ── Sound slots ────────────────────────────────────────────────────
-- Built-in FileDataIDs picked from common addon-friendly Blizzard cues:
--   8959    = "RaidWarning"        – sharp single ding, good for PRs
--   569883  = PVPFlagTaken         – small bell, combat end
--   567432  = UI_Bnet_Toast        – chime, combat start
--   8454    = MapPing              – generic click, resets
-- Boss kill / wipe use named SOUNDKIT entries where the client has them and
-- fall back to RaidWarning (8959) otherwise — SOUNDKIT keys differ between
-- Classic and Retail, and indexing a missing one yields nil rather than an
-- error, so the `or` catches it on every client.
local SK = _G.SOUNDKIT or {}

Sounds.SLOTS = {
    combat_start = { file = "combat_start.ogg", fallback = 567432, label = "Combat Start" },
    combat_end   = { file = "combat_end.ogg",   fallback = 569883, label = "Combat End" },
    new_record   = { file = "level_up.ogg",     fallback = 8959,   label = "New Personal Record" },
    reset        = { file = "ding.ogg",         fallback = 8454,   label = "Reset Data" },
    boss_kill    = { file = "boss_kill.ogg",    fallback = SK.UI_RAID_BOSS_DEFEATED or 8959, label = "Boss Kill" },
    boss_wipe    = { file = "boss_wipe.ogg",    fallback = SK.IG_QUEST_FAILED or 8959,       label = "Wipe" },
}

local CUSTOM_DIR = "Interface\\AddOns\\EpicDamageMeter\\Sounds\\"

local function GetProfile()
    return EDM.db and EDM.db.profile and EDM.db.profile.sounds
end

-- True if this event should play right now (master toggle + per-event override).
function Sounds:IsEnabled(event)
    local p = GetProfile()
    if not p or p.enabled == false then return false end
    if p.events and p.events[event] == false then return false end
    return true
end

-- Internal: pick exactly ONE source and play it. Bypass=true skips the gate
-- (used by the Settings preview button).
local function PlayEvent(self, event, bypass)
    if not bypass and not self:IsEnabled(event) then return end
    local slot = self.SLOTS[event]; if not slot then return end
    local p = GetProfile()

    -- 1) LibSharedMedia override
    if p and p.lsm and p.lsm[event] and LSM then
        local path = LSM:Fetch("sound", p.lsm[event], true)
        if path and path ~= "" then
            PlaySoundFile(path, "Master")
            return
        end
    end

    -- 2) Custom file in Sounds\ folder. WoW returns (willPlay, handle);
    --    if the file is missing, willPlay is false and we fall through.
    if p == nil or p.useCustomFiles ~= false then
        if slot.file then
            local willPlay = PlaySoundFile(CUSTOM_DIR .. slot.file, "Master")
            if willPlay then return end
        end
    end

    -- 3) Built-in Blizzard sound (FileDataID).
    if slot.fallback then
        if type(slot.fallback) == "number" then
            PlaySound(slot.fallback, "Master")
        else
            PlaySoundFile(slot.fallback, "Master")
        end
    end
end

-- ── Public API ────────────────────────────────────────────────────
function Sounds:Play(event)    PlayEvent(self, event, false) end
function Sounds:Preview(event) PlayEvent(self, event, true)  end

function Sounds:CombatStart() self:Play("combat_start") end
function Sounds:CombatEnd()   self:Play("combat_end")   end
function Sounds:NewRecord()   self:Play("new_record")   end
function Sounds:Reset()       self:Play("reset")        end

-- One call for the end of a boss encounter; the outcome picks the cue. Both
-- can be silenced individually, so a player who only wants to hear wipes can
-- have that.
function Sounds:EncounterEnd(success)
    self:Play(success and "boss_kill" or "boss_wipe")
end
