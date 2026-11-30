--[[
    EpicDamageMeter - WindowGroup
    Detachable window-group system: windows snap to each other's edges and
    then move together as a group.

    Each UI.Instance carries a `snap` set:  snap[otherId] = true
    Two windows are in the same group iff a path through `snap` edges
    connects them (transitive closure). A group moves together: when any
    member starts dragging, every group member follows via OnUpdate and a
    cached offset. On release we check each still-ungrouped instance for
    edge-proximity (<= SNAP_DIST px) and, if close, align + add to the
    snap set.

    A per-window lock pill (top-right of the title bar) is visible only
    while the window belongs to a group of size > 1. Clicking it dissolves
    that window from its group (clears every snap edge that references it
    and its own snap set).
]]

local ADDON_NAME, EDM = ...
EDM.UI = EDM.UI or {}
EDM.UI.WindowGroup = {}
local WG = EDM.UI.WindowGroup

local function L(key)
    local t = _G.EpicDamageMeter_Locale
    if t and t[key] then return t[key] end
    return key
end

local SNAP_DIST   = 22    -- px within which edges will snap (more "magnetic" feel)
local MOVE_EPS    = 0.05  -- ignore sub-pixel updates
local ACCENT      = {0.48, 0.72, 1.00}
local ACCENT_HOT  = {0.60, 0.50, 1.00}

-- Internal state ----------------------------------------------------
WG._dragging = nil         -- the instance currently being dragged
WG._offsets  = nil         -- {[instId] = {dx, dy}} relative to _dragging
WG._updater  = nil         -- shared OnUpdate frame

local function GetInstances()
    return EDM.UI and EDM.UI.instances or {}
end

local function EnsureSnap(inst)
    if not inst.snap then inst.snap = {} end
    return inst.snap
end

-- Transitive closure via BFS ---------------------------------------
function WG:GetGroup(inst)
    local insts = GetInstances()
    local seen = { [inst.id] = inst }
    local queue = { inst }
    local head = 1
    while queue[head] do
        local cur = queue[head]; head = head + 1
        EnsureSnap(cur)
        for otherId in pairs(cur.snap) do
            local other = insts[otherId]
            if other and not seen[otherId] then
                seen[otherId] = other
                queue[#queue + 1] = other
            end
        end
    end
    return seen
end

function WG:GroupSize(inst)
    local n = 0
    for _ in pairs(self:GetGroup(inst)) do n = n + 1 end
    return n
end

-- Edge helpers -----------------------------------------------------
local function RectOf(f)
    local l, b = f:GetLeft(), f:GetBottom()
    local w, h = f:GetWidth(), f:GetHeight()
    if not l or not b then return nil end
    return l, b, l + w, b + h
end

local function EdgesOverlap(a1, a2, b1, b2)
    return not (a2 < b1 or b2 < a1)
end

-- OnUpdate: move group members to match dragged instance position --
local function movement_update()
    local drag = WG._dragging
    if not drag or not drag.frame then return end
    local dx0, dy0 = drag.frame:GetLeft(), drag.frame:GetBottom()
    if not dx0 then return end
    for instId, off in pairs(WG._offsets or {}) do
        local insts = GetInstances()
        local inst = insts[instId]
        if inst and inst ~= drag and inst.frame then
            local curL, curB = inst.frame:GetLeft(), inst.frame:GetBottom()
            local wantL, wantB = dx0 + off.dx, dy0 + off.dy
            if curL and (math.abs(curL - wantL) > MOVE_EPS or math.abs(curB - wantB) > MOVE_EPS) then
                inst.frame:ClearAllPoints()
                inst.frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", wantL, wantB)
            end
        end
    end
end

local function EnsureUpdater()
    if WG._updater then return WG._updater end
    local f = CreateFrame("Frame")
    f:Hide()
    f:SetScript("OnUpdate", movement_update)
    WG._updater = f
    return f
end

-- Drag lifecycle ---------------------------------------------------
function WG:OnDragStart(inst)
    if EDM.db and EDM.db.profile and EDM.db.profile.locked then return end
    local group = self:GetGroup(inst)
    WG._dragging = inst
    WG._offsets = {}
    local bL, bB = inst.frame:GetLeft(), inst.frame:GetBottom()
    if bL then
        for id, other in pairs(group) do
            if other ~= inst and other.frame and other.frame:GetLeft() then
                WG._offsets[id] = {
                    dx = other.frame:GetLeft() - bL,
                    dy = other.frame:GetBottom() - bB,
                }
                -- Unanchor so we can freely reposition via SetPoint
                other.frame:StopMovingOrSizing()
            end
        end
    end
    inst.frame:StartMoving()
    EnsureUpdater():Show()
end

function WG:OnDragStop(inst)
    inst.frame:StopMovingOrSizing()
    if WG._updater then WG._updater:Hide() end
    WG._dragging = nil
    WG._offsets = nil

    -- After drag, every group member needs its position persisted and a
    -- snap-check against ungrouped windows.
    local group = self:GetGroup(inst)
    self:TrySnapGroup(group)
    for _, member in pairs(group) do
        if member.SavePosition then pcall(member.SavePosition, member) end
    end
    -- Critical: a fresh snap may have grown the group from 1 → 2+. Refresh
    -- every lock button so the unlock icon actually appears on both windows.
    self:RefreshAll()
end

-- Snap detection: for each group member, scan ungrouped windows and
-- glue edges that are within SNAP_DIST of each other.
function WG:TrySnapGroup(group)
    local insts = GetInstances()
    for _, inst in pairs(group) do
        if inst.frame and not (inst.noSnap) then
            local aL, aB, aR, aT = RectOf(inst.frame)
            if aL then
                for otherId, other in pairs(insts) do
                    if other and other ~= inst and not group[otherId]
                       and other.frame and not other.noSnap then
                        local bL, bB, bR, bT = RectOf(other.frame)
                        if bL then
                            local snapped = false
                            -- Right edge of 'other' near left edge of inst,
                            -- with vertical overlap → snap horizontally
                            if math.abs(aL - bR) <= SNAP_DIST
                               and EdgesOverlap(aB, aT, bB, bT) then
                                local newL = bR
                                local newB = aB
                                -- snap top/bottom if close
                                if math.abs(aT - bT) <= SNAP_DIST then newB = bT - (aT - aB) end
                                if math.abs(aB - bB) <= SNAP_DIST then newB = bB end
                                self:MoveTo(inst, newL, newB)
                                snapped = true
                            elseif math.abs(aR - bL) <= SNAP_DIST
                                   and EdgesOverlap(aB, aT, bB, bT) then
                                local newL = bL - (aR - aL)
                                local newB = aB
                                if math.abs(aT - bT) <= SNAP_DIST then newB = bT - (aT - aB) end
                                if math.abs(aB - bB) <= SNAP_DIST then newB = bB end
                                self:MoveTo(inst, newL, newB)
                                snapped = true
                            elseif math.abs(aB - bT) <= SNAP_DIST
                                   and EdgesOverlap(aL, aR, bL, bR) then
                                local newB = bT
                                local newL = aL
                                if math.abs(aL - bL) <= SNAP_DIST then newL = bL end
                                if math.abs(aR - bR) <= SNAP_DIST then newL = bR - (aR - aL) end
                                self:MoveTo(inst, newL, newB)
                                snapped = true
                            elseif math.abs(aT - bB) <= SNAP_DIST
                                   and EdgesOverlap(aL, aR, bL, bR) then
                                local newB = bB - (aT - aB)
                                local newL = aL
                                if math.abs(aL - bL) <= SNAP_DIST then newL = bL end
                                if math.abs(aR - bR) <= SNAP_DIST then newL = bR - (aR - aL) end
                                self:MoveTo(inst, newL, newB)
                                snapped = true
                            end

                            if snapped then
                                EnsureSnap(inst)[otherId] = true
                                EnsureSnap(other)[inst.id] = true
                                -- Growing the group invalidates our outer
                                -- iteration; restart scan.
                                return self:TrySnapGroup(self:GetGroup(inst))
                            end
                        end
                    end
                end
            end
        end
    end
end

function WG:MoveTo(inst, left, bottom)
    if not inst.frame then return end
    inst.frame:ClearAllPoints()
    inst.frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left, bottom)
    -- Every call here is a deliberate reposition, so the window counts as
    -- placed by the user from now on. Without this, SavePosition refuses to
    -- write it: its guard against a default position overwriting a stored one
    -- only lets a window through once dragging or resizing has marked it, and
    -- neither of those happens when a window is moved by snapping to another.
    inst._userPlaced = true
end

-- Break a single window off its group -----------------------------
function WG:BreakFromGroup(inst)
    if not inst or not inst.snap then return end
    local myId = inst.id
    -- Clear every edge that points at us from other instances
    for otherId in pairs(inst.snap) do
        local other = GetInstances()[otherId]
        if other and other.snap then
            other.snap[myId] = nil
        end
    end
    inst.snap = {}
    if inst._groupLockBtn then inst._groupLockBtn:Hide() end
    -- Refresh other lock buttons — their group size may have shrunk
    for _, other in pairs(GetInstances()) do
        if other ~= inst then self:RefreshLockButton(other) end
    end
end

-- Dissolve whole group ---------------------------------------------
function WG:DissolveGroup(inst)
    local group = self:GetGroup(inst)
    for _, member in pairs(group) do
        member.snap = {}
        if member._groupLockBtn then member._groupLockBtn:Hide() end
    end
end

-- Lock pill button on title bar -----------------------------------
-- Shown only while the instance is grouped with at least one other.
-- Lock-pin button styled to match the existing title-bar button row
-- (integrated icon, only visible when this window is grouped).
-- Ungroup button, rebuilt to follow the reference meter's approach.
--
-- What it looked like before and why each part was wrong:
--   * an 18x18 panel with a black fill, a coloured border and a second
--     inner fill, holding an 11x12 icon. The reference draws a bare 13x13
--     button with no panel at all — a boxed icon reads as a stray widget
--     dropped onto the bars, which is exactly how it looked.
--   * parked wherever the user last dragged it, floating inside the data
--     area. The reference pins its equivalent directly above the resize
--     grip in the corner, out of the way of the content.
--   * permanently visible, fading out ON hover. That is backwards: it sat
--     over the bars the whole time and then disappeared the moment you
--     reached for it. The reference keeps it at zero alpha and only shows
--     it while the cursor is on the window.
--
-- Dragging is gone with it: it only existed to move a button that should
-- not have been sitting in the content area in the first place. A saved
-- lockPos in an old profile is simply ignored.
-- The reference uses 13x13, but its padlock comes from a hand-drawn skin
-- atlas that stays legible that small. The stock Blizzard padlock does not —
-- at 13px it's a smudge. Sized up until the shackle actually reads.
local LOCK_SIZE = 32

local function AnchorLockButton(btn, inst)
    btn:ClearAllPoints()
    local parent = inst.frame
    if not parent then return end
    if inst.resizeHandle then
        -- Stacked on the resize grip, like the reference does.
        btn:SetPoint("BOTTOM", inst.resizeHandle, "TOP", 0, 6)
    else
        btn:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -4, 28)
    end
end

function WG:EnsureLockButton(inst)
    if inst._groupLockBtn then return inst._groupLockBtn end
    local parent = inst.frame
    if not parent then return end

    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(LOCK_SIZE, LOCK_SIZE)
    btn:SetFrameLevel(parent:GetFrameLevel() + 10)
    btn:RegisterForClicks("LeftButtonUp")
    AnchorLockButton(btn, inst)

    -- Bare padlock: normal + additive highlight, no panel behind it. The
    -- addon's own line icon, matching the title bar buttons.
    local LOCK_ICON = "Interface\\AddOns\\EpicDamageMeter\\Textures\\icon_lock"
    btn:SetNormalTexture(LOCK_ICON)
    btn:SetHighlightTexture(LOCK_ICON, "ADD")
    local nt = btn:GetNormalTexture()
    if nt then nt:SetVertexColor(0.95, 0.96, 1.0, 0.9) end
    local ht = btn:GetHighlightTexture()
    if ht then ht:SetVertexColor(0.55, 0.70, 1.0, 0.6) end

    -- Visible only while the cursor is on the meter -------------------
    -- Polled rather than driven by OnEnter/OnLeave: moving onto a bar is
    -- leaving the parent frame as far as those events are concerned, which
    -- would make the button blink on and off as the cursor crosses rows.
    -- IsMouseOver() covers the whole rectangle including children.
    btn:SetAlpha(0)
    btn:SetScript("OnUpdate", function(self, elapsed)
        self._fadeT = (self._fadeT or 0) + elapsed
        if self._fadeT < 0.1 then return end
        self._fadeT = 0
        local over = parent:IsMouseOver() or self:IsMouseOver()
        local target = over and 1 or 0
        if self:GetAlpha() ~= target then self:SetAlpha(target) end
    end)

    btn:SetScript("OnEnter", function(self)
        self:SetAlpha(1)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOPRIGHT")
            GameTooltip:AddLine(L("Window Group"))
            GameTooltip:AddLine("|cff9999aa" .. L("Click to detach this window from its group") .. "|r", 1, 1, 1, true)
            GameTooltip:AddLine("|cff9999aa" .. L("Shift-Click to dissolve the entire group") .. "|r", 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function(self)
        if GameTooltip then GameTooltip:Hide() end
    end)
    btn:SetScript("OnClick", function(_, mouseButton)
        if IsShiftKeyDown and IsShiftKeyDown() then
            WG:DissolveGroup(inst)
        else
            WG:BreakFromGroup(inst)
        end
    end)

    inst._groupLockBtn = btn
    btn:Hide()
    return btn
end

function WG:RefreshLockButton(inst)
    local btn = self:EnsureLockButton(inst)
    if not btn then return end
    if self:GroupSize(inst) > 1 then btn:Show() else btn:Hide() end
end

function WG:RefreshAll()
    for _, inst in pairs(GetInstances()) do
        self:RefreshLockButton(inst)
    end
end

-- Hook patching: called once per instance to install drag wrappers
function WG:AttachTo(inst)
    if inst._wgAttached then return end
    inst._wgAttached = true
    EnsureSnap(inst)
    self:EnsureLockButton(inst)

    -- Wrap the two OnDragStart/Stop scripts that MainFrame sets on both
    -- the frame itself and the title bar. MainFrame has already attached
    -- its handlers; we replace them with group-aware versions that still
    -- respect the profile-wide lock flag.
    local function makeStart() return function()
        if EDM.db and EDM.db.profile and EDM.db.profile.locked then return end
        WG:OnDragStart(inst)
    end end
    local function makeStop() return function()
        WG:OnDragStop(inst)
    end end

    if inst.frame then
        inst.frame:SetScript("OnDragStart", makeStart())
        inst.frame:SetScript("OnDragStop", makeStop())
    end
    if inst.titleBar then
        inst.titleBar:SetScript("OnDragStart", makeStart())
        inst.titleBar:SetScript("OnDragStop", makeStop())
    end

    self:RefreshLockButton(inst)
    -- Also refresh neighbours (group size for others may have changed)
    for _, other in pairs(GetInstances()) do
        if other ~= inst then self:RefreshLockButton(other) end
    end
end

-- Drop snap edges that point at instances which no longer exist.
-- Called once at startup so a saved state from a previous session
-- doesn't keep the lock pill visible on a window that has no living
-- peers anymore.
function WG:PruneStaleEdges()
    local insts = GetInstances()
    for _, inst in pairs(insts) do
        if type(inst.snap) == "table" then
            for otherId in pairs(inst.snap) do
                if not insts[otherId] then
                    inst.snap[otherId] = nil
                end
            end
        end
    end
end

-- Walk existing instances + hook future ones ----------------------
function WG:Initialize()
    local UI = EDM.UI
    if not UI then return end

    self:PruneStaleEdges()

    for _, inst in pairs(UI.instances or {}) do
        self:AttachTo(inst)
    end

    -- Hook CreateNewInstance so fresh windows auto-join the system.
    if UI.CreateNewInstance and not UI._wgHooked then
        hooksecurefunc(UI, "CreateNewInstance", function()
            for _, inst in pairs(UI.instances or {}) do
                if not inst._wgAttached then WG:AttachTo(inst) end
            end
        end)
        UI._wgHooked = true
    end
end
