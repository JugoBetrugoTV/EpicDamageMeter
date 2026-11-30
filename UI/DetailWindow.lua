--[[
    EpicDamageMeter - DetailWindow
    Per-player breakdown: abilities, healing, targets, damage taken.
]]

local ADDON_NAME, EDM = ...

EDM.DetailWindow = {}
local DetailWindow = EDM.DetailWindow
local Utils = EDM.Utils
local C = EDM.Constants

local function L(key)
    local t = _G.EpicDamageMeter_Locale
    if t and t[key] then return t[key] end
    return key
end

--- STATE ---
DetailWindow.frame = nil
DetailWindow.currentActor = nil
DetailWindow.currentInstance = nil
DetailWindow.abilityBars = {}
DetailWindow.selectedTab = 1
DetailWindow.scrollOffset = 0
DetailWindow.spellDetailFrame = nil

-- Colors and constants
local COLORS = {
    bg          = { 0.04, 0.04, 0.06, 0.97 },
    titleBg     = { 0.08, 0.08, 0.11, 1 },
    headerBg    = { 0.05, 0.05, 0.07, 1 },
    tabBg       = { 0.06, 0.06, 0.08, 1 },
    tabActive   = { 0.12, 0.14, 0.22, 1 },
    tabBorder   = { 0.18, 0.20, 0.30, 0.5 },
    accent      = { 0.35, 0.65, 1.0, 1 },
    accentDim   = { 0.20, 0.30, 0.55, 0.5 },
    border      = { 0.15, 0.18, 0.25, 0.6 },
    text        = { 0.95, 0.95, 0.97, 1 },
    textDim     = { 0.60, 0.62, 0.70, 1 },
    textMuted   = { 0.45, 0.48, 0.55, 1 },
    dmgBar      = { 0.80, 0.20, 0.15, 0.70 },
    healBar     = { 0.18, 0.75, 0.28, 0.70 },
    targetBar   = { 0.80, 0.50, 0.12, 0.70 },
    dtakenBar   = { 0.70, 0.18, 0.18, 0.70 },
    closeNormal = { 0.40, 0.10, 0.10, 0.4 },
    closeHover  = { 0.75, 0.18, 0.18, 0.8 },
}

local BAR_HEIGHT = 30
local BAR_SPACING = 2
local MAX_BARS = 50
local SCROLL_SPEED = 28

-- Helpers
local function SetColor(obj, colorKey, method)
    local c = COLORS[colorKey]
    if method == "backdrop" then
        obj:SetBackdropColor(c[1], c[2], c[3], c[4])
    elseif method == "border" then
        obj:SetBackdropBorderColor(c[1], c[2], c[3], c[4])
    elseif method == "texture" then
        obj:SetColorTexture(c[1], c[2], c[3], c[4])
    elseif method == "text" then
        obj:SetTextColor(c[1], c[2], c[3], c[4])
    end
end

local function CreateSimpleBackdrop()
    return {
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    }
end

local function GetDuration()
    local DB = EDM.Database
    if not DB then return 1 end
    local inst = DetailWindow.currentInstance
    local segment
    if inst then
        if inst.segmentIndex == -1 then
            segment = DB.Data.overallSegment
        elseif inst.segmentIndex and inst.segmentIndex > 0 then
            segment = DB.Data.segments and DB.Data.segments[inst.segmentIndex]
        else
            segment = DB.Data.currentSegment
        end
    else
        segment = DB.Data.currentSegment
    end
    local d = segment and DB:GetSegmentDuration(segment) or 0
    if d <= 0 then d = 1 end
    return d, segment
end

--- INITIALIZE ---
function DetailWindow:Initialize()
    if self.frame then return end

    local f = CreateFrame("Frame", "EDMDetailWindow", UIParent, "BackdropTemplate")
    f:SetSize(520, 580)  -- v2.4.12: room for the 6-pill row (was 460x560)
    f:SetPoint("CENTER", 200, 0)
    f:SetFrameStrata("HIGH")
    f:SetFrameLevel(20)
    f:SetMovable(true)
    f:SetResizable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:SetResizeBounds(440, 340, 780, 860)

    f:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    SetColor(f, "bg", "backdrop")
    SetColor(f, "border", "border")

    self.frame = f

    self:CreateTitleBar()
    self:CreateHeader()
    self:CreateTabs()
    self:CreateContentArea()
    self:CreateResizeHandle()

    -- Draggable via title bar
    self.titleBar:EnableMouse(true)
    self.titleBar:RegisterForDrag("LeftButton")
    self.titleBar:SetScript("OnDragStart", function() f:StartMoving() end)
    self.titleBar:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)

    f:SetScript("OnSizeChanged", function() self:OnResize() end)

    -- ESC to close
    tinsert(UISpecialFrames, "EDMDetailWindow")

    f:Hide()
end

-- Title bar
function DetailWindow:CreateTitleBar()
    local bar = CreateFrame("Frame", nil, self.frame)
    bar:SetHeight(28)
    bar:SetPoint("TOPLEFT", 1, -1)
    bar:SetPoint("TOPRIGHT", -1, -1)

    bar.bg = bar:CreateTexture(nil, "BACKGROUND")
    bar.bg:SetAllPoints()
    bar.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(bar.bg, "VERTICAL", 0.10, 0.10, 0.14, 1, 0.06, 0.06, 0.09, 1)

    -- Top accent line (matches tracker)
    bar.topAccent = bar:CreateTexture(nil, "OVERLAY", nil, 2)
    bar.topAccent:SetHeight(1)
    bar.topAccent:SetPoint("TOPLEFT", 0, 0)
    bar.topAccent:SetPoint("TOPRIGHT", 0, 0)
    bar.topAccent:SetColorTexture(0.35, 0.65, 1.0, 0.4)

    -- Bottom separator
    bar.accent = bar:CreateTexture(nil, "OVERLAY")
    bar.accent:SetHeight(1)
    bar.accent:SetPoint("BOTTOMLEFT")
    bar.accent:SetPoint("BOTTOMRIGHT")
    bar.accent:SetColorTexture(0.18, 0.18, 0.22, 0.4)

    -- Title icon
    bar.icon = bar:CreateTexture(nil, "ARTWORK", nil, 2)
    bar.icon:SetSize(18, 18)
    bar.icon:SetPoint("LEFT", 8, 0)
    bar.icon:SetTexture("Interface\\Icons\\INV_Misc_Spyglass_03")
    bar.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    -- Title text
    bar.title = bar:CreateFontString(nil, "OVERLAY")
    bar.title:SetPoint("LEFT", bar.icon, "RIGHT", 6, 0)
    EDM_SF(bar.title, EDM_F(), 11, "OUTLINE")
    bar.title:SetShadowOffset(1, -1)
    bar.title:SetShadowColor(0, 0, 0, 0.8)

    -- Close button (matches tracker style)
    local close = CreateFrame("Button", nil, bar)
    close:SetSize(22, 22)
    close:SetPoint("RIGHT", -4, 0)

    close.bg = close:CreateTexture(nil, "BACKGROUND")
    close.bg:SetAllPoints()
    close.bg:SetColorTexture(1, 1, 1, 0)

    close.icon = close:CreateTexture(nil, "OVERLAY")
    close.icon:SetSize(12, 12)
    close.icon:SetPoint("CENTER", 0, 0)
    close.icon:SetTexture("Interface\\AddOns\\EpicDamageMeter\\Textures\\icon_close")
    close.icon:SetVertexColor(0.45, 0.45, 0.50, 0.7)

    close:SetScript("OnClick", function() self.frame:Hide() end)
    close:SetScript("OnEnter", function(btn)
        btn.icon:SetVertexColor(1, 0.35, 0.35, 1)
        btn.bg:SetColorTexture(1, 0.35, 0.35, 0.12)
    end)
    close:SetScript("OnLeave", function(btn)
        btn.icon:SetVertexColor(0.45, 0.45, 0.50, 0.7)
        btn.bg:SetColorTexture(1, 1, 1, 0)
    end)

    self.titleBar = bar
end

-- Build one stat pill. A pill is a vertical card: tiny dim label on top,
-- a big value, and an optional smaller sub-value (e.g. "0 DPS").
-- Pills now sized for a 6-pill row (smaller value font + tighter padding)
-- so labels like "INTERRUPTS" don't get truncated.
local function CreateStatPill(parent, key, accent)
    local p = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    p:SetBackdrop(CreateSimpleBackdrop())
    p:SetBackdropColor(0.08, 0.08, 0.11, 0.92)
    p:SetBackdropBorderColor(0.18, 0.20, 0.28, 0.95)

    -- Bottom accent (thicker than top for visual weight when active)
    p.accentBot = p:CreateTexture(nil, "ARTWORK", nil, 2)
    p.accentBot:SetHeight(2)
    p.accentBot:SetPoint("BOTTOMLEFT", 1, 1)
    p.accentBot:SetPoint("BOTTOMRIGHT", -1, 1)
    p.accentBot:SetColorTexture(accent[1], accent[2], accent[3], 0.85)

    -- Top accent (thin) — keeps the symmetry/glow feel
    p.accentTop = p:CreateTexture(nil, "ARTWORK", nil, 2)
    p.accentTop:SetHeight(1)
    p.accentTop:SetPoint("TOPLEFT", 1, -1)
    p.accentTop:SetPoint("TOPRIGHT", -1, -1)
    p.accentTop:SetColorTexture(accent[1], accent[2], accent[3], 0.55)

    -- Inner depth gradient (lights from the top)
    p.bgGrad = p:CreateTexture(nil, "BACKGROUND", nil, 1)
    p.bgGrad:SetPoint("TOPLEFT", 1, -1)
    p.bgGrad:SetPoint("BOTTOMRIGHT", -1, 1)
    p.bgGrad:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(p.bgGrad, "VERTICAL", accent[1] * 0.12, accent[2] * 0.12, accent[3] * 0.12, 0.45,
                                 0.04, 0.04, 0.06, 0.30)

    p.label = p:CreateFontString(nil, "OVERLAY")
    p.label:SetPoint("TOP", 0, -4)
    p.label:SetPoint("LEFT", 2, 0)
    p.label:SetPoint("RIGHT", -2, 0)
    EDM_SF(p.label, EDM_F(), 7, "")
    p.label:SetTextColor(0.62, 0.65, 0.72, 1)
    p.label:SetJustifyH("CENTER")
    p.label:SetWordWrap(false)

    p.value = p:CreateFontString(nil, "OVERLAY")
    p.value:SetPoint("TOP", p.label, "BOTTOM", 0, -3)
    EDM_SF(p.value, EDM_F(), 13, "OUTLINE")
    p.value:SetTextColor(0.96, 0.97, 1.0, 1)
    p.value:SetShadowOffset(1, -1)
    p.value:SetShadowColor(0, 0, 0, 0.9)

    p.sub = p:CreateFontString(nil, "OVERLAY")
    p.sub:SetPoint("BOTTOM", 0, 5)
    EDM_SF(p.sub, EDM_F(), 8, "")
    p.sub:SetTextColor(accent[1], accent[2], accent[3], 1)

    p._key = key
    return p
end

-- Player header
function DetailWindow:CreateHeader()
    local h = CreateFrame("Frame", nil, self.frame)
    h:SetHeight(96)
    h:SetPoint("TOPLEFT", self.titleBar, "BOTTOMLEFT", 0, 0)
    h:SetPoint("TOPRIGHT", self.titleBar, "BOTTOMRIGHT", 0, 0)

    -- Subtle gradient background (slightly darker than title bar)
    h.bg = h:CreateTexture(nil, "BACKGROUND")
    h.bg:SetAllPoints()
    h.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(h.bg, "VERTICAL", 0.07, 0.07, 0.10, 1, 0.04, 0.04, 0.06, 1)

    -- Class-tinted accent band on top (updated in UpdateHeader to actor's class color)
    h.classBand = h:CreateTexture(nil, "ARTWORK", nil, 2)
    h.classBand:SetHeight(2)
    h.classBand:SetPoint("TOPLEFT", 0, 0)
    h.classBand:SetPoint("TOPRIGHT", 0, 0)
    h.classBand:SetColorTexture(0.35, 0.65, 1.0, 0.6)

    -- Bottom separator (custom texture with fade)
    h.sep = h:CreateTexture(nil, "ARTWORK")
    h.sep:SetHeight(2)
    h.sep:SetPoint("BOTTOMLEFT", 0, 0)
    h.sep:SetPoint("BOTTOMRIGHT", 0, 0)
    h.sep:SetTexture("Interface\\AddOns\\EpicDamageMeter\\Textures\\separator")

    -- Class halo: large soft glow behind icon, class-tinted in UpdateHeader.
    h.halo = h:CreateTexture(nil, "BACKGROUND", nil, 1)
    h.halo:SetSize(74, 74)
    h.halo:SetPoint("LEFT", 6, 10)
    h.halo:SetTexture("Interface\\Buttons\\WHITE8X8")
    h.halo:SetBlendMode("ADD")
    h.halo:SetVertexColor(0.35, 0.65, 1.0, 0)
    h.halo:SetAlpha(0.18)

    -- Class icon with subtle border
    h.iconFrame = CreateFrame("Frame", nil, h, "BackdropTemplate")
    h.iconFrame:SetSize(54, 54)
    h.iconFrame:SetPoint("LEFT", 14, 10)
    h.iconFrame:SetBackdrop(CreateSimpleBackdrop())
    h.iconFrame:SetBackdropColor(0.05, 0.05, 0.07, 1)
    h.iconFrame:SetBackdropBorderColor(0.18, 0.22, 0.32, 0.7)

    h.icon = h.iconFrame:CreateTexture(nil, "ARTWORK")
    h.icon:SetSize(48, 48)
    h.icon:SetPoint("CENTER")
    h.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    -- Inner highlight on icon (gives a "lit from above" feel)
    h.iconGloss = h.iconFrame:CreateTexture(nil, "OVERLAY")
    h.iconGloss:SetSize(48, 24)
    h.iconGloss:SetPoint("TOP", 0, -3)
    h.iconGloss:SetTexture("Interface\\Buttons\\WHITE8X8")
    h.iconGloss:SetBlendMode("ADD")
    EDM_SG(h.iconGloss, "VERTICAL", 1, 1, 1, 0.18, 1, 1, 1, 0)

    -- Name — large class-colored
    h.name = h:CreateFontString(nil, "OVERLAY")
    h.name:SetPoint("TOPLEFT", h.iconFrame, "TOPRIGHT", 12, -2)
    EDM_SF(h.name, EDM_F(), 16, "OUTLINE")
    h.name:SetShadowOffset(1, -1)
    h.name:SetShadowColor(0, 0, 0, 0.9)

    -- Realm/role/spec hint (small, dim) — populated in UpdateHeader
    h.subtitle = h:CreateFontString(nil, "OVERLAY")
    h.subtitle:SetPoint("TOPLEFT", h.name, "BOTTOMLEFT", 1, -1)
    EDM_SF(h.subtitle, EDM_F(), 9, "")
    SetColor(h.subtitle, "textMuted", "text")

    -- Stat pills row. Each pill is a vertical card with label/value/sub.
    -- accents (RGB) drive each pill's tinted top accent.
    -- v2.4.12: split the old "INT / DSP" combo pill into two clear pills
    -- — "INTERRUPTS" and "DISPELS" — so the labels are self-explanatory.
    h.pills = {}
    local pillDefs = {
        { key = "damage",     label = "DAMAGE",     accent = { 1.00, 0.40, 0.40 } },
        { key = "healing",    label = "HEALING",    accent = { 0.40, 1.00, 0.50 } },
        { key = "absorbs",    label = "ABSORBS",    accent = { 0.95, 0.80, 0.35 } },
        { key = "deaths",     label = "DEATHS",     accent = { 0.85, 0.45, 0.85 } },
        { key = "interrupts", label = "INTERRUPTS", accent = { 0.45, 0.85, 1.00 } },
        { key = "dispels",    label = "DISPELS",    accent = { 0.55, 0.75, 0.95 } },
    }

    h.pillsRow = CreateFrame("Frame", nil, h)
    h.pillsRow:SetPoint("LEFT", h.iconFrame, "RIGHT", 12, 0)
    h.pillsRow:SetPoint("RIGHT", h, "RIGHT", -8, 0)
    h.pillsRow:SetPoint("BOTTOM", h, "BOTTOM", 0, 8)
    h.pillsRow:SetHeight(48)

    -- Lay out pills with equal-flex widths (computed each layout in OnResize).
    h._pillDefs = pillDefs
    for i, def in ipairs(pillDefs) do
        local pill = CreateStatPill(h.pillsRow, def.key, def.accent)
        pill:SetPoint("TOP", h.pillsRow, "TOP", 0, 0)
        pill:SetPoint("BOTTOM", h.pillsRow, "BOTTOM", 0, 0)
        pill.label:SetText(def.label)
        h.pills[def.key] = pill
        h.pills[i] = pill  -- index-access for layout loop
    end

    -- Initial layout (re-runs in OnResize too).
    h._layoutPills = function()
        local n = #pillDefs
        local total = h.pillsRow:GetWidth() or 320
        local gap = 4
        local pw = math.max(40, math.floor((total - gap * (n - 1)) / n))
        for i, pill in ipairs(h.pills) do
            if type(i) == "number" then
                pill:ClearAllPoints()
                pill:SetPoint("TOPLEFT", h.pillsRow, "TOPLEFT", (i - 1) * (pw + gap), 0)
                pill:SetSize(pw, h.pillsRow:GetHeight() or 48)
            end
        end
    end
    h.pillsRow:SetScript("OnSizeChanged", h._layoutPills)

    -- Backwards-compat stubs: UpdateHeader still writes to stats1/stats2 in
    -- some older code paths. Make them silent no-ops by giving them an API
    -- shim that routes to the pills (or just absorbs the call).
    h.stats1 = setmetatable({}, { __index = function() return function() end end })
    h.stats2 = setmetatable({}, { __index = function() return function() end end })

    self.header = h
end

-- Tabs — segmented-control style with full-height active background and
-- a top accent strip in the tab-type's color (red=dmg, green=heal, etc.)
function DetailWindow:CreateTabs()
    local tf = CreateFrame("Frame", nil, self.frame)
    tf:SetHeight(32)
    tf:SetPoint("TOPLEFT", self.header, "BOTTOMLEFT", 0, 0)
    tf:SetPoint("TOPRIGHT", self.header, "BOTTOMRIGHT", 0, 0)

    tf.bg = tf:CreateTexture(nil, "BACKGROUND")
    tf.bg:SetAllPoints()
    tf.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(tf.bg, "VERTICAL", 0.04, 0.04, 0.06, 1, 0.03, 0.03, 0.05, 1)

    -- Bottom separator
    tf.sep = tf:CreateTexture(nil, "ARTWORK")
    tf.sep:SetHeight(1)
    tf.sep:SetPoint("BOTTOMLEFT", 0, 0)
    tf.sep:SetPoint("BOTTOMRIGHT", 0, 0)
    tf.sep:SetColorTexture(0.12, 0.14, 0.20, 0.7)

    local TPATH = "Interface\\AddOns\\EpicDamageMeter\\Textures\\"
    local tabDefs = {
        { name = "Damage",    icon = TPATH .. "icon_tab_damage",   accent = { 1.00, 0.40, 0.40 } },
        { name = "Healing",   icon = TPATH .. "icon_tab_healing",  accent = { 0.40, 1.00, 0.50 } },
        { name = "Targets",   icon = TPATH .. "icon_tab_targets",  accent = { 0.95, 0.65, 0.25 } },
        { name = "Dmg Taken", icon = TPATH .. "icon_tab_dmgtaken", accent = { 0.95, 0.30, 0.35 } },
        -- Avoidance is tank-only data (the reference tracks it for tanks
        -- alone), so the tab shows an explanatory empty state for everyone
        -- else rather than being hidden and shifting the tab layout around.
        { name = "Avoidance", icon = TPATH .. "icon_tab_dmgtaken", accent = { 0.45, 0.75, 1.00 } },
    }

    self.tabs = {}
    self._tabDefs = tabDefs
    local n = #tabDefs

    -- Container that holds the tabs side-by-side with small gap.
    tf._layout = function()
        local total = tf:GetWidth() or 380
        local gap = 2
        local pad = 4
        local w = math.max(60, math.floor((total - pad * 2 - gap * (n - 1)) / n))
        for i, tab in ipairs(self.tabs) do
            tab:ClearAllPoints()
            tab:SetPoint("LEFT", tf, "LEFT", pad + (i - 1) * (w + gap), 0)
            tab:SetSize(w, 30)
        end
    end
    tf:SetScript("OnSizeChanged", tf._layout)

    for i, def in ipairs(tabDefs) do
        local tab = CreateFrame("Button", nil, tf)
        tab:SetSize(100, 30)

        -- Resting background (gradient that subtly darkens on hover, brightens on active)
        tab.bg = tab:CreateTexture(nil, "BACKGROUND")
        tab.bg:SetAllPoints()
        tab.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
        EDM_SG(tab.bg, "VERTICAL", 0.06, 0.06, 0.09, 0, 0.03, 0.03, 0.05, 0)

        -- Top accent strip (full color = active, 0 alpha = resting)
        tab.topAccent = tab:CreateTexture(nil, "OVERLAY", nil, 2)
        tab.topAccent:SetHeight(2)
        tab.topAccent:SetPoint("TOPLEFT", 1, -1)
        tab.topAccent:SetPoint("TOPRIGHT", -1, -1)
        tab.topAccent:SetColorTexture(def.accent[1], def.accent[2], def.accent[3], 0)
        tab._accent = def.accent

        tab.icon = tab:CreateTexture(nil, "ARTWORK")
        tab.icon:SetSize(14, 14)
        tab.icon:SetPoint("LEFT", 8, 0)
        tab.icon:SetTexture(def.icon)
        tab.icon:SetVertexColor(0.55, 0.58, 0.65, 1)

        tab.text = tab:CreateFontString(nil, "OVERLAY")
        EDM_SF(tab.text, EDM_F(), 10, "OUTLINE")
        tab.text:SetPoint("LEFT", tab.icon, "RIGHT", 5, 0)
        tab.text:SetText(L(def.name))
        tab.text:SetTextColor(0.55, 0.55, 0.60, 1)
        tab.text:SetShadowOffset(1, -1)
        tab.text:SetShadowColor(0, 0, 0, 0.7)

        -- Bottom indicator (matches accent when active)
        tab.activeLine = tab:CreateTexture(nil, "OVERLAY")
        tab.activeLine:SetHeight(2)
        tab.activeLine:SetPoint("BOTTOMLEFT", 1, 0)
        tab.activeLine:SetPoint("BOTTOMRIGHT", -1, 0)
        tab.activeLine:SetColorTexture(def.accent[1], def.accent[2], def.accent[3], 1)
        tab.activeLine:Hide()

        tab:SetScript("OnClick", function() self:SelectTab(i) end)
        tab:SetScript("OnEnter", function(btn)
            if self.selectedTab ~= i then
                EDM_SG(btn.bg, "VERTICAL",
                    btn._accent[1] * 0.18, btn._accent[2] * 0.18, btn._accent[3] * 0.18, 0.5,
                    0.04, 0.04, 0.06, 0.5)
                btn.icon:SetVertexColor(0.85, 0.85, 0.88, 1)
                btn.text:SetTextColor(0.85, 0.85, 0.88, 1)
                btn.topAccent:SetColorTexture(btn._accent[1], btn._accent[2], btn._accent[3], 0.35)
            end
        end)
        tab:SetScript("OnLeave", function(btn)
            if self.selectedTab ~= i then
                EDM_SG(btn.bg, "VERTICAL", 0.06, 0.06, 0.09, 0, 0.03, 0.03, 0.05, 0)
                btn.icon:SetVertexColor(0.55, 0.58, 0.65, 1)
                btn.text:SetTextColor(0.55, 0.55, 0.60, 1)
                btn.topAccent:SetColorTexture(btn._accent[1], btn._accent[2], btn._accent[3], 0)
            end
        end)

        self.tabs[i] = tab
    end

    self.tabFrame = tf
    tf._layout()
end

-- Content area (scrollable)
function DetailWindow:CreateContentArea()
    local c = CreateFrame("Frame", nil, self.frame)
    c:SetPoint("TOPLEFT", self.tabFrame, "BOTTOMLEFT", 4, -2)
    c:SetPoint("BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", -4, 18)
    c:SetClipsChildren(true)

    self.scrollChild = CreateFrame("Frame", nil, c)
    self.scrollChild:SetPoint("TOPLEFT", 0, 0)
    self.scrollChild:SetWidth(c:GetWidth() or 380)
    self.scrollChild:SetHeight(1)
    self.scrollChild:EnableMouse(false)

    -- Mouse wheel scrolling — do NOT use EnableMouse(true) to avoid blocking bar events
    c:EnableMouseWheel(true)
    c:SetScript("OnMouseWheel", function(_, delta)
        self:OnScroll(delta)
    end)

    self.content = c
end

function DetailWindow:CreateResizeHandle()
    local rh = CreateFrame("Frame", nil, self.frame)
    rh:SetSize(14, 14)
    rh:SetPoint("BOTTOMRIGHT", -1, 1)
    rh:EnableMouse(true)
    rh:SetFrameLevel(self.frame:GetFrameLevel() + 10)

    -- Custom grip dots (diagonal pattern)
    for i = 0, 2 do
        local dot = rh:CreateTexture(nil, "OVERLAY")
        dot:SetSize(2, 2)
        dot:SetPoint("BOTTOMRIGHT", -(i * 4) - 2, (i * 4) + 2)
        dot:SetColorTexture(0.35, 0.40, 0.50, 0.5)
        if i == 0 then
            local d2 = rh:CreateTexture(nil, "OVERLAY"); d2:SetSize(2, 2)
            d2:SetPoint("BOTTOMRIGHT", -2, 6); d2:SetColorTexture(0.35, 0.40, 0.50, 0.5)
            local d3 = rh:CreateTexture(nil, "OVERLAY"); d3:SetSize(2, 2)
            d3:SetPoint("BOTTOMRIGHT", -6, 2); d3:SetColorTexture(0.35, 0.40, 0.50, 0.5)
        end
    end

    rh:SetScript("OnMouseDown", function(_, btn)
        if btn == "LeftButton" then self.frame:StartSizing("BOTTOMRIGHT") end
    end)
    rh:SetScript("OnMouseUp", function()
        self.frame:StopMovingOrSizing()
    end)
end

function DetailWindow:OnScroll(delta)
    local maxScroll = math.max(0, (self.scrollChild:GetHeight() or 0) - (self.content:GetHeight() or 200))
    self.scrollOffset = self.scrollOffset - (delta * SCROLL_SPEED)
    self.scrollOffset = math.max(0, math.min(maxScroll, self.scrollOffset))
    self.scrollChild:SetPoint("TOPLEFT", 0, self.scrollOffset)
end

function DetailWindow:OnResize()
    if self.scrollChild and self.content then
        self.scrollChild:SetWidth(self.content:GetWidth() or 380)
    end
    -- Re-layout the new header pill row and tab row so they expand/contract.
    if self.header and self.header._layoutPills then
        self.header._layoutPills()
    end
    if self.tabFrame and self.tabFrame._layout then
        self.tabFrame._layout()
    end
    if self.currentActor then
        self:SelectTab(self.selectedTab)
    end
end

--- SHOW / HIDE / UPDATE ---
-- Get Blizzard session parameters for C_DamageMeter API calls
-- Returns: sessionType (or "expired"), sessionId (for expired), useFromID (bool)
function DetailWindow:GetBlzSessionParams()
    local inst = self.currentInstance
    local DST = Enum and Enum.DamageMeterSessionType or {}

    -- Use stored session info from last UpdateBarsFromDamageMeter if available
    if inst and inst._blzSessionType then
        return inst._blzSessionType, inst._blzSessionId
    end

    -- Fallback: derive from segmentIndex
    if inst then
        if inst.segmentIndex == -1 then
            return DST.Overall or 0, nil
        elseif inst.segmentIndex > 0 and inst.blzSessionId then
            return "expired", inst.blzSessionId
        end
    end
    return DST.Current or 1, nil
end

-- Call C_DamageMeter.GetCombatSessionSourceFromType with correct session params
-- Uses GetCombatSessionSourceFromType for Current/Overall,
-- GetCombatSessionSourceFromID for expired sessions
function DetailWindow:CallSpellAPI(enumType, guid)
    if not guid then return nil end
    -- Pass GUID through as-is (plain string OR SecretValue): the sourceGUID
    -- from C_DamageMeter.combatSources is passed directly to
    -- GetCombatSessionSourceFromType / GetCombatSessionSourceFromID.
    --
    -- We try multiple sources in order and accept the first non-empty
    -- result, because the Blizzard "Current" session is wiped almost
    -- immediately after PLAYER_REGEN_ENABLED — so we branch on segment
    -- type (TYPE/Current vs ID/expired). We fall
    -- through every option here so the right one is found regardless of
    -- when the user clicks.
    local sessionType, sessionId = self:GetBlzSessionParams()
    local DST = Enum and Enum.DamageMeterSessionType or {}
    local CURRENT = DST.Current or 1

    local function tryByID(id)
        if not id or not C_DamageMeter.GetCombatSessionSourceFromID then return nil end
        local ok, r = pcall(C_DamageMeter.GetCombatSessionSourceFromID, id, enumType, guid, nil)
        if ok and r and r.combatSpells and #r.combatSpells > 0 then return r end
        return nil
    end
    local function tryByType(t)
        if t == nil or not C_DamageMeter.GetCombatSessionSourceFromType then return nil end
        local ok, r = pcall(C_DamageMeter.GetCombatSessionSourceFromType, t, enumType, guid, nil)
        if ok and r and r.combatSpells and #r.combatSpells > 0 then return r end
        return nil
    end

    -- Preferred source, based on the instance's last-render context.
    local result
    if sessionType == "expired" and sessionId then
        result = tryByID(sessionId)
        if result then return result end
        result = tryByType(CURRENT)
    else
        result = tryByType(sessionType or CURRENT)
        if result then return result end
        -- Fall through to the latest finalised session id Core tracks
        local latestId = EDM.Core and EDM.Core.latestBlzSessionId or nil
        result = tryByID(latestId)
    end
    return result
end

-- Call C_DamageMeter.GetCombatSessionFromType with correct session params
function DetailWindow:CallSessionAPI(enumType)
    local sessionType, sessionId = self:GetBlzSessionParams()
    local ok, result
    if sessionType == "expired" and sessionId and C_DamageMeter.GetCombatSessionFromID then
        ok, result = pcall(C_DamageMeter.GetCombatSessionFromID, sessionId, enumType)
    else
        ok, result = pcall(C_DamageMeter.GetCombatSessionFromType, sessionType, enumType)
    end
    -- A table that refuses to be read; callers treat nil as "no data".
    if ok and result and Utils.IsUnreadableTable(result) then return nil end
    return ok and result or nil
end

-- Shared GUID resolution for every C_DamageMeter source lookup (see
-- Core:ResolveActorGUID). Kept in one place so the detail window and the
-- breakdown browser can never disagree about which actor they are asking for.
function DetailWindow.ResolveGUID(actor)
    if not actor then return nil end
    if EDM.Core and EDM.Core.ResolveActorGUID then
        local guid = EDM.Core:ResolveActorGUID(actor)
        if guid then return guid end
    end
    local guid = actor.guid
    if guid and not (issecretvalue and issecretvalue(guid)) then return guid end
    return nil
end

function DetailWindow:Show(actor, instance, plainGUID)
    if not actor then return end
    if not self.frame then self:Initialize() end

    -- During Retail combat the bar's actorData is a SYNTHETIC object built
    -- live from C_DamageMeter.combatSources — it has zero abilities, plus
    -- its `guid` may be a SecretValue whose identity differs from the one
    -- our SyncSpellBreakdown used as a table key in segment.actors.
    -- So when we get one of those, fall back to a NAME-based lookup
    -- against the current segment (names are plain strings, stable), and
    -- swap to the segment actor that has abilities populated. If still
    -- empty, run an on-demand snapshot and search again.
    local function findSegmentActorByName(seg, name)
        if not seg or not seg.actors or not name then return nil end
        for _, a in pairs(seg.actors) do
            if a and Utils.IsSameName(a.name, name) and a.abilities and next(a.abilities) then
                return a
            end
        end
        return nil
    end

    if not actor.abilities or not next(actor.abilities) then
        local DBData = EDM.Database and EDM.Database.Data
        local seg = DBData and DBData.currentSegment
        local hit = findSegmentActorByName(seg, actor.name)
        if not hit and EDM.Core and EDM.Core.SyncSpellBreakdown and seg then
            -- Snapshot now then retry
            pcall(EDM.Core.SyncSpellBreakdown, EDM.Core, seg)
            hit = findSegmentActorByName(seg, actor.name)
        end
        -- Also try the overall segment as a last resort
        if not hit then
            hit = findSegmentActorByName(DBData and DBData.overallSegment, actor.name)
        end
        if hit then
            -- Carry over class/guid from the synthetic actor since the
            -- segment one might lack them, but keep the rich abilities.
            hit.class = hit.class or actor.class
            actor = hit
        end
    end

    self.currentActor = actor
    self.currentInstance = instance
    -- Never a SecretValue: the C_DamageMeter source APIs cannot match on one.
    self.secretGUID = plainGUID or DetailWindow.ResolveGUID(actor)
    self.scrollOffset = 0

    self:UpdateHeader()
    self:SelectTab(self.selectedTab)
    self.frame:Show()
end

function DetailWindow:Hide()
    if self.frame then self.frame:Hide() end
end

function DetailWindow:Update()
    if not self.frame or not self.frame:IsShown() then return end
    if not self.currentActor then return end

    -- Refresh actor data from segment (only for plain guid, not SecretValues)
    local DB = EDM.Database
    local _, segment = GetDuration()
    local guid = self.currentActor.guid
    if segment and guid and not (issecretvalue and issecretvalue(guid)) then
        local updated = segment.actors[guid]
        if updated then self.currentActor = updated end
    end

    self:UpdateHeader()
    self:SelectTab(self.selectedTab)
end

function DetailWindow:UpdateHeader()
    local actor = self.currentActor
    if not actor then return end

    local h = self.header
    h.icon:SetTexture(Utils.GetClassIcon(actor.class))

    -- Class color drives the name, halo glow, top accent band, and pill subs.
    local r, g, b = Utils.GetClassColor(actor.class)
    local nameHex = string.format("|cff%02x%02x%02x", r * 255, g * 255, b * 255)
    -- string.format: in combat the name is a SecretValue, and `..` raises on one,
    -- which took the whole window down when a bar was opened during a fight.
    h.name:SetText(string.format("%s%s|r", nameHex, Utils.RemoveRealmName(actor.name, actor.guid) or "Unknown"))
    h.classBand:SetColorTexture(r, g, b, 0.75)
    h.halo:SetVertexColor(r, g, b, 1)
    h.iconFrame:SetBackdropBorderColor(r * 0.65, g * 0.65, b * 0.65, 0.9)

    -- Subtitle: class name in muted form (could be expanded to spec/role later).
    local classDisplay = (actor.class or ""):gsub("^%l", string.upper):lower():gsub("^%l", string.upper)
    h.subtitle:SetText(classDisplay ~= "" and classDisplay or "")

    -- Title bar
    -- string.format rather than `..`: a SecretValue name cannot be concatenated.
    self.titleBar.title:SetText(string.format("%s — %s",
        Utils.RemoveRealmName(actor.name, actor.guid) or L("Unknown"), L("Details")))

    local duration = GetDuration()
    local numberFmt = (EDM.db and EDM.db.profile.display and EDM.db.profile.display.numberFormat) or "SHORT"
    -- v2.4.14: route every value through ResolveNumber first so SecretValues
    -- can't leak a raw float like "777.76580810547 DPS" into the UI.
    -- AbbreviateNumbers handled the abbreviation but didn't round low values.
    local function Abbr(v)
        if v == nil then return "0" end
        local n = Utils.ResolveNumber(v)
        return Utils.FormatNumber(n, numberFmt)
    end

    -- Try C_DamageMeter live (Retail). Fall back to database actor.
    local dmgTotal, dmgPS, healTotal, healPS
    local guid = self.secretGUID or actor.guid
    -- We also pull the SESSION-level data so we can read durationSeconds
    -- (the actual combat duration the meter measured, which often differs
    -- from the DB segment duration when the segment was reset). Without
    -- this, the header's DPS fallback divides by 1s and shows "1.2M DPS"
    -- — or worse, the API-provided rate is 0 and we'd just display 0.
    local sessionSecs
    if EDM.useMeterAPI and C_DamageMeter and C_DamageMeter.GetCombatSessionSourceFromType and guid then
        local Enum = _G.Enum
        local DMT = Enum and Enum.DamageMeterType or {}
        local dmgSession  = self:CallSpellAPI(DMT.DamageDone or 0, guid)
        local healSession = self:CallSpellAPI(DMT.HealingDone or 2, guid)
        if dmgSession then
            dmgTotal = dmgSession.totalAmount
            dmgPS    = dmgSession.amountPerSecond
            sessionSecs = dmgSession.durationSeconds or sessionSecs
        end
        if healSession then
            healTotal = healSession.totalAmount
            healPS    = healSession.amountPerSecond
            sessionSecs = sessionSecs or healSession.durationSeconds
        end
        -- Last-resort: query the session itself (not the player-source) for
        -- duration when neither source carried it.
        if not sessionSecs then
            local sess = self:CallSessionAPI(DMT.DamageDone or 0)
            if sess then sessionSecs = sess.durationSeconds end
        end
    end
    if dmgTotal == nil then
        dmgTotal = actor.damage or 0
        dmgPS    = (actor.damage or 0) / duration
    end
    if healTotal == nil then
        healTotal = actor.healing or 0
        healPS    = (actor.healing or 0) / duration
    end

    -- Pick the best duration: session-reported (matches the combat the meter
    -- actually saw) > DB segment > 1.
    -- A secret duration counts as none (comparing it would raise), as it does
    -- for the reference.
    if issecretvalue and issecretvalue(sessionSecs) then sessionSecs = nil end
    local rateDur = (sessionSecs and sessionSecs > 0 and sessionSecs) or (duration > 0 and duration) or 1

    -- amountPerSecond is often nil / 0 / a tainted-zero SecretValue even
    -- when totalAmount has a value. ResolveNumber unwraps SecretValues
    -- safely; treat anything <= 0 as "missing" and recompute from totals.
    local dmgPSn  = Utils.ResolveNumber(dmgPS)
    local healPSn = Utils.ResolveNumber(healPS)
    if (not dmgPS) or dmgPSn <= 0 then
        dmgPS = Utils.ResolveNumber(dmgTotal) / rateDur
    end
    if (not healPS) or healPSn <= 0 then
        healPS = Utils.ResolveNumber(healTotal) / rateDur
    end

    -- Populate pills. Helper handles the "zero" dim styling for any pill —
    -- when a stat is 0, the value text becomes muted and the top accent
    -- fades, so the eye skips empty stats and focuses on the meaningful ones.
    local function setPill(key, value, sub, isZero, accent)
        local p = h.pills and h.pills[key]
        if not p then return end
        p.value:SetText(value or "0")
        p.sub:SetText(sub or "")
        if isZero then
            p.value:SetTextColor(0.45, 0.48, 0.55, 1)
            p.sub:SetTextColor(0.38, 0.42, 0.48, 1)
            p.label:SetTextColor(0.42, 0.45, 0.52, 1)
            p:SetBackdropColor(0.05, 0.05, 0.07, 0.55)
            p:SetBackdropBorderColor(0.10, 0.12, 0.18, 0.50)
            if p.accentTop then p.accentTop:SetAlpha(0.15) end
            if p.accentBot then p.accentBot:SetAlpha(0.25) end
            if p.bgGrad   then p.bgGrad:SetAlpha(0.25) end
        else
            p.value:SetTextColor(0.96, 0.97, 1.0, 1)
            p.label:SetTextColor(0.62, 0.65, 0.72, 1)
            if accent then
                p.sub:SetTextColor(accent[1], accent[2], accent[3], 1)
            end
            p:SetBackdropColor(0.08, 0.08, 0.11, 0.92)
            p:SetBackdropBorderColor(0.18, 0.20, 0.28, 0.95)
            if p.accentTop then p.accentTop:SetAlpha(1) end
            if p.accentBot then p.accentBot:SetAlpha(1) end
            if p.bgGrad   then p.bgGrad:SetAlpha(1) end
        end
    end

    -- Resolve into clean numbers for zero-check (SecretValues fail >0 test
    -- otherwise — Utils.ResolveNumber handles both).
    local dmgN  = Utils.ResolveNumber(dmgTotal)
    local healN = Utils.ResolveNumber(healTotal)
    local absN  = Utils.ResolveNumber(actor.absorbs or 0)
    local deaths = actor.deaths or 0
    local ints   = actor.interrupts or 0
    local disps  = actor.dispels or 0

    -- Activity %: how much of the fight this actor was actually doing things.
    -- Only meaningful on the CLEU path (where we track active time); shows
    -- nothing when unavailable (e.g. Retail C_DamageMeter sources).
    local activityStr = ""
    do
        local segDur = (duration and duration > 0) and duration or 0
        local actSecs = actor.activeTime or 0
        if segDur > 0 and actSecs > 0 then
            local pct = math.min(100, (actSecs / segDur) * 100)
            activityStr = string.format("  \194\183  %d%% %s", math.floor(pct + 0.5), L("active") or "active")
        end
    end

    setPill("damage",     Abbr(dmgTotal),  Abbr(dmgPS) .. " DPS" .. activityStr,  dmgN == 0,   { 1.00, 0.45, 0.45 })
    setPill("healing",    Abbr(healTotal), Abbr(healPS) .. " HPS", healN == 0,  { 0.45, 1.00, 0.55 })
    setPill("absorbs",    Abbr(actor.absorbs or 0), "",            absN == 0,   { 0.95, 0.80, 0.35 })
    setPill("deaths",     tostring(deaths), "",                    deaths == 0, { 0.85, 0.45, 0.85 })
    setPill("interrupts", tostring(ints),   "",                    ints == 0,   { 0.45, 0.85, 1.00 })
    setPill("dispels",    tostring(disps),  "",                    disps == 0,  { 0.55, 0.75, 0.95 })

    -- Re-layout pills now in case the row size changed since Initialize.
    if h._layoutPills then h._layoutPills() end
end

-- Tab selection
function DetailWindow:SelectTab(index)
    self.selectedTab = index
    self.scrollOffset = 0
    if self.scrollChild then
        self.scrollChild:SetPoint("TOPLEFT", 0, 0)
    end

    for i, tab in ipairs(self.tabs) do
        if i == index then
            -- Active: tinted gradient using the tab's accent color, accent
            -- bars at top and bottom, icon and text bright.
            EDM_SG(tab.bg, "VERTICAL",
                tab._accent[1] * 0.28, tab._accent[2] * 0.28, tab._accent[3] * 0.28, 0.65,
                0.05, 0.05, 0.07, 0.7)
            -- The tab icons are white line art; the accent gives the active
            -- one its colour (the old icons carried their own).
            tab.icon:SetDesaturated(false)
            tab.icon:SetVertexColor(tab._accent[1], tab._accent[2], tab._accent[3], 1)
            tab.text:SetTextColor(0.97, 0.97, 1.00, 1)
            tab.topAccent:SetColorTexture(tab._accent[1], tab._accent[2], tab._accent[3], 0.9)
            tab.activeLine:Show()
        else
            EDM_SG(tab.bg, "VERTICAL", 0.06, 0.06, 0.09, 0, 0.03, 0.03, 0.05, 0)
            tab.icon:SetDesaturated(true)
            tab.icon:SetVertexColor(0.55, 0.58, 0.65, 1)
            tab.text:SetTextColor(0.55, 0.55, 0.60, 1)
            tab.topAccent:SetColorTexture(tab._accent[1], tab._accent[2], tab._accent[3], 0)
            tab.activeLine:Hide()
        end
    end

    self:ClearContent()

    if index == 1 then     self:ShowDamageAbilities()
    elseif index == 2 then self:ShowHealingAbilities()
    elseif index == 3 then self:ShowTargets()
    elseif index == 4 then self:ShowDamageTaken()
    elseif index == 5 then self:ShowAvoidance()
    end
end

function DetailWindow:ClearContent()
    for _, bar in ipairs(self.abilityBars) do
        bar:Hide()
        bar:SetScript("OnEnter", nil)
        bar:SetScript("OnLeave", nil)
        bar:SetScript("OnClick", nil)
    end
end

-- Ability bar pool
function DetailWindow:GetAbilityBar(index)
    local bar
    if self.abilityBars[index] then
        bar = self.abilityBars[index]
    else
        bar = self:CreateAbilityBar()
        self.abilityBars[index] = bar
    end

    -- Reset state that may have been modified by ShowEmptyMessage
    bar.iconFrame:Show()
    bar.accentStrip:Show()
    bar.percent:ClearAllPoints()
    bar.percent:SetPoint("BOTTOMRIGHT", -7, 4)
    -- Rank badge starts hidden each acquisition; show* can opt in for top N.
    if bar.rankBadge then bar.rankBadge:Hide() end
    if bar.rankBadgeText then bar.rankBadgeText:Hide() end
    bar:Show()
    return bar
end

function DetailWindow:CreateAbilityBar()
    local bar = CreateFrame("Button", nil, self.scrollChild)
    bar:SetHeight(BAR_HEIGHT)
    bar:EnableMouse(true)
    bar:RegisterForClicks("AnyUp")

    -- Layered background:
    --   bgTex     : flat very-dark base
    --   bgGrad    : vertical gradient on top to give depth
    -- The colored fill is the StatusBar above these.
    bar.bgTex = bar:CreateTexture(nil, "BACKGROUND")
    bar.bgTex:SetAllPoints()
    bar.bgTex:SetColorTexture(0.04, 0.04, 0.06, 0.95)

    bar.bgGrad = bar:CreateTexture(nil, "BACKGROUND", nil, 1)
    bar.bgGrad:SetAllPoints()
    bar.bgGrad:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(bar.bgGrad, "VERTICAL", 0.08, 0.08, 0.11, 0.85, 0.04, 0.04, 0.06, 0.55)

    -- Status bar fill (skin-aware texture)
    bar.statusBar = CreateFrame("StatusBar", nil, bar)
    bar.statusBar:SetPoint("TOPLEFT", 0, 0)
    bar.statusBar:SetPoint("BOTTOMRIGHT", 0, 0)
    bar.statusBar:SetMinMaxValues(0, 1)
    local LSM = LibStub("LibSharedMedia-3.0", true)
    local barTexName = EDM.db and EDM.db.profile and EDM.db.profile.bars and EDM.db.profile.bars.texture or "EDM Modern"
    local barTex = (LSM and LSM:Fetch("statusbar", barTexName)) or "Interface\\TargetingFrame\\UI-StatusBar"
    bar.statusBar:SetStatusBarTexture(barTex)
    bar.statusBar:SetAlpha(0.85)
    bar.statusBar:EnableMouse(false)

    -- IMPORTANT: the gloss/shadow overlays must live on bar.statusBar, not
    -- on bar itself. statusBar covers the bar end-to-end and child frames
    -- render above their parent — overlays placed on `bar` would be hidden
    -- behind the colored fill. Putting them on statusBar at OVERLAY draws
    -- them above the fill.

    -- Gloss overlay: top-of-bar light highlight (lights the bar from above)
    bar.gloss = bar.statusBar:CreateTexture(nil, "OVERLAY", nil, 1)
    bar.gloss:SetPoint("TOPLEFT", 0, 0)
    bar.gloss:SetPoint("TOPRIGHT", 0, 0)
    bar.gloss:SetHeight(math.floor(BAR_HEIGHT * 0.50))
    bar.gloss:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(bar.gloss, "VERTICAL", 1, 1, 1, 0.18, 1, 1, 1, 0)

    -- Bottom shadow gradient for depth
    bar.shadow = bar.statusBar:CreateTexture(nil, "OVERLAY", nil, 0)
    bar.shadow:SetPoint("BOTTOMLEFT", 0, 0)
    bar.shadow:SetPoint("BOTTOMRIGHT", 0, 0)
    bar.shadow:SetHeight(math.floor(BAR_HEIGHT * 0.45))
    bar.shadow:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(bar.shadow, "VERTICAL", 0, 0, 0, 0, 0, 0, 0, 0.40)

    -- Right-edge soft highlight on the fill leading edge for extra depth.
    bar.edgeGlow = bar.statusBar:CreateTexture(nil, "OVERLAY", nil, 2)
    bar.edgeGlow:SetWidth(2)
    bar.edgeGlow:SetPoint("TOP", bar.statusBar, "TOP", 0, 0)
    bar.edgeGlow:SetPoint("BOTTOM", bar.statusBar, "BOTTOM", 0, 0)
    bar.edgeGlow:SetTexture("Interface\\Buttons\\WHITE8X8")
    bar.edgeGlow:SetBlendMode("ADD")
    bar.edgeGlow:SetVertexColor(1, 1, 1, 0.5)
    bar.edgeGlow:Hide()  -- shown/positioned by the show* loops if desired

    -- Left accent strip — colored per tab type, set in show*. 3px wide.
    bar.accentStrip = bar:CreateTexture(nil, "OVERLAY", nil, 3)
    bar.accentStrip:SetSize(3, BAR_HEIGHT)
    bar.accentStrip:SetPoint("LEFT", 0, 0)
    bar.accentStrip:SetTexture("Interface\\Buttons\\WHITE8X8")
    bar.accentStrip:SetVertexColor(0.5, 0.5, 0.5, 0)

    -- Icon — slightly larger, with a thin dark border for separation
    bar.iconFrame = CreateFrame("Frame", nil, bar, "BackdropTemplate")
    bar.iconFrame:SetSize(BAR_HEIGHT - 4, BAR_HEIGHT - 4)
    bar.iconFrame:SetPoint("LEFT", 6, 0)
    bar.iconFrame:SetFrameLevel((bar:GetFrameLevel() or 1) + 1)
    bar.iconFrame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    bar.iconFrame:SetBackdropColor(0, 0, 0, 1)
    bar.iconFrame:SetBackdropBorderColor(0, 0, 0, 0.85)

    bar.icon = bar.iconFrame:CreateTexture(nil, "OVERLAY")
    bar.icon:SetSize(BAR_HEIGHT - 8, BAR_HEIGHT - 8)
    bar.icon:SetPoint("CENTER")
    bar.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    -- Rank badge (small circle on top-left of icon, shown for top 3)
    bar.rankBadge = bar.iconFrame:CreateTexture(nil, "OVERLAY", nil, 4)
    bar.rankBadge:SetSize(12, 12)
    bar.rankBadge:SetPoint("TOPLEFT", -2, 2)
    bar.rankBadge:SetTexture("Interface\\Buttons\\WHITE8X8")
    bar.rankBadge:Hide()
    bar.rankBadgeText = bar.iconFrame:CreateFontString(nil, "OVERLAY")
    EDM_SF(bar.rankBadgeText, EDM_F(), 7, "OUTLINE")
    bar.rankBadgeText:SetPoint("CENTER", bar.rankBadge, "CENTER", 0, 0)
    bar.rankBadgeText:SetTextColor(0.05, 0.05, 0.08, 1)
    bar.rankBadgeText:Hide()

    -- Spell name (top-left) — readable size, ellipses on overflow
    bar.name = bar:CreateFontString(nil, "OVERLAY")
    bar.name:SetPoint("TOPLEFT", bar.iconFrame, "TOPRIGHT", 8, -3)
    EDM_SF(bar.name, EDM_F(), 11, "OUTLINE")
    bar.name:SetJustifyH("LEFT")
    bar.name:SetWordWrap(false)
    bar.name:SetShadowOffset(1, -1)
    bar.name:SetShadowColor(0, 0, 0, 0.9)
    bar.name:SetTextColor(0.96, 0.97, 1.00, 1)

    -- Sub text (bottom-left) — hits / crits / extras
    bar.subText = bar:CreateFontString(nil, "OVERLAY")
    bar.subText:SetPoint("BOTTOMLEFT", bar.iconFrame, "BOTTOMRIGHT", 8, 3)
    EDM_SF(bar.subText, EDM_F(), 9, "")
    bar.subText:SetJustifyH("LEFT")
    bar.subText:SetWordWrap(false)
    SetColor(bar.subText, "textMuted", "text")

    -- Value (top-right) — bold, monospace-like alignment
    bar.value = bar:CreateFontString(nil, "OVERLAY")
    bar.value:SetPoint("TOPRIGHT", -7, -4)
    EDM_SF(bar.value, EDM_F(), 11, "OUTLINE")
    bar.value:SetShadowOffset(1, -1)
    bar.value:SetShadowColor(0, 0, 0, 0.9)
    bar.value:SetTextColor(1, 1, 1, 1)

    -- Percent (bottom-right) — secondary
    bar.percent = bar:CreateFontString(nil, "OVERLAY")
    bar.percent:SetPoint("BOTTOMRIGHT", -7, 4)
    EDM_SF(bar.percent, EDM_F(), 9, "")
    SetColor(bar.percent, "textDim", "text")

    -- Left-hand texts yield to the right-hand ones instead of reserving a
    -- fixed 90px. That reserve was a guess and too small for real content —
    -- a targets row reads "8.8K DPS · 28.9%", which is wider than 90px at
    -- this font size and grew leftward straight across the sub text.
    -- Anchoring to the right column's left edge makes the split exact.
    -- Corner-to-corner anchors on purpose: the left texts are pinned by their
    -- TOP/BOTTOM corners, so pairing them with a centre-y RIGHT anchor would
    -- over-constrain the vertical axis.
    bar.name:SetPoint("TOPRIGHT", bar.value, "TOPLEFT", -8, 0)
    bar.subText:SetPoint("BOTTOMRIGHT", bar.percent, "BOTTOMLEFT", -8, 0)

    -- Hover highlight: subtle white wash + tiny outward accent on the left strip
    bar.highlight = bar:CreateTexture(nil, "HIGHLIGHT")
    bar.highlight:SetAllPoints()
    bar.highlight:SetTexture("Interface\\AddOns\\EpicDamageMeter\\Textures\\highlight_bar")
    bar.highlight:SetVertexColor(1, 1, 1, 0.22)

    -- Bottom separator line (subtle row delineation)
    bar.divider = bar:CreateTexture(nil, "OVERLAY", nil, 5)
    bar.divider:SetHeight(1)
    bar.divider:SetPoint("BOTTOMLEFT", 0, 0)
    bar.divider:SetPoint("BOTTOMRIGHT", 0, 0)
    bar.divider:SetColorTexture(0, 0, 0, 0.55)

    return bar
end

-- Get spells from C_DamageMeter API (Retail) or actor.abilities (Classic).
-- Returns sorted array of {spellId, name, icon, amount, perSecond, hits, crits, ...}
-- Retail: build a target list for an actor by inverting the Blizzard meter's
-- EnemyDamageTaken view — each enemy session lists WHO hit it for how much, so
-- collecting the entries where the hitter is our actor yields their targets.
-- Returns an array of { name, damage } (may be empty). CLEU is not registerable
-- on Retail, so this is the only per-target source there.
function DetailWindow:GetTargetsFromAPI(actor)
    local out = {}
    if not (EDM.useMeterAPI and actor and C_DamageMeter and C_DamageMeter.GetCombatSessionFromType) then
        return out
    end
    local Enum = _G.Enum
    local DMT  = Enum and Enum.DamageMeterType or {}
    local DST  = Enum and Enum.DamageMeterSessionType or {}
    local enemyEnum = DMT.EnemyDamageTaken
    if not enemyEnum then return out end

    local sessionType = DST.Current or 1
    if self.currentInstance and self.currentInstance.segmentIndex == -1 then
        sessionType = DST.Overall or 0
    end

    -- Enemy session list; the Current session is wiped fast after combat, so
    -- fall back to the last finalised session id.
    local session
    local ok, res = pcall(C_DamageMeter.GetCombatSessionFromType, sessionType, enemyEnum)
    if ok and res and res.combatSources and #res.combatSources > 0 then session = res end
    if not session then
        local latestId = EDM.Core and EDM.Core.latestBlzSessionId
        if latestId and C_DamageMeter.GetCombatSessionFromID then
            local ok2, res2 = pcall(C_DamageMeter.GetCombatSessionFromID, latestId, enemyEnum)
            if ok2 and res2 and res2.combatSources and #res2.combatSources > 0 then
                session = res2
                sessionType = "expired"
                self._enemySessionId = latestId
            end
        end
    end
    if not session then return out end

    -- Who are we matching against? Prefer a plain name; local player falls
    -- back to UnitName("player") when the actor name is secret/missing.
    local targetGUID = self.secretGUID or actor.guid
    local myName = actor.name
    if (not myName or (issecretvalue and issecretvalue(myName)))
       and targetGUID and not (issecretvalue and issecretvalue(targetGUID))
       and targetGUID == UnitGUID("player") then
        myName = UnitName("player")
    end
    if not myName or (issecretvalue and issecretvalue(myName)) then return out end

    -- For each enemy: fetch its source detail keyed by sourceCreatureID with
    -- guid = nil (this is the shape the API expects for the EnemyDamageTaken
    -- view). The enemy's combatSpells are PER-ATTACKER entries — the attacker
    -- name sits in combatSpellDetails.unitName and totalAmount is already that
    -- attacker's full damage against this enemy. The matching entry for our
    -- player IS the target row; percent is the share of the ENEMY's total.
    for _, enemy in ipairs(session.combatSources) do
        local creatureID = enemy.sourceCreatureID
        if creatureID and not (issecretvalue and issecretvalue(creatureID)) then
            local detail
            if sessionType == "expired" and C_DamageMeter.GetCombatSessionSourceFromID then
                local okd, d = pcall(C_DamageMeter.GetCombatSessionSourceFromID, self._enemySessionId, enemyEnum, nil, creatureID)
                if okd then detail = d end
            else
                local okd, d = pcall(C_DamageMeter.GetCombatSessionSourceFromType, sessionType, enemyEnum, nil, creatureID)
                if okd then detail = d end
            end
            if detail and detail.combatSpells then
                local enemyTotal = Utils.ResolveNumber(enemy.totalAmount) or 0
                for _, sp in ipairs(detail.combatSpells) do
                    local d2 = sp.combatSpellDetails
                    local n = d2 and d2.unitName
                    if n and not (issecretvalue and issecretvalue(n)) then
                        local eqOk, eq = pcall(function() return n == myName end)
                        if eqOk and eq then
                            local amt = Utils.ResolveNumber(sp.totalAmount) or 0
                            if amt > 0 then
                                local eName = enemy.name
                                if issecretvalue and issecretvalue(eName) then eName = nil end
                                out[#out + 1] = {
                                    name   = eName or (L("Unknown") or "?"),
                                    damage = amt,
                                    dps    = Utils.ResolveNumber(sp.amountPerSecond) or 0,
                                    pct    = enemyTotal > 0 and (amt / enemyTotal * 100) or nil,
                                    _enemy = enemy,
                                }
                            end
                            break
                        end
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b) return (a.damage or 0) > (b.damage or 0) end)
    return out
end

function DetailWindow:GetSpellsFromAPI(actor, isDamage)
    -- Try C_DamageMeter spell API (Retail — works during and after combat)
    -- Use secretGUID (SecretValue from combatSource) — passed DIRECTLY to API (no pcall!)
    local guid = self.secretGUID or actor.guid
    -- Retail only: Classic-family clients that expose C_DamageMeter must use
    -- the CLEU database instead, so the breakdown matches the bars' segment
    -- (and gets the richer per-spell data: normal/crit split, casts).
    if EDM.useMeterAPI and C_DamageMeter and C_DamageMeter.GetCombatSessionSourceFromType and guid then
        local enumType
        if isDamage then
            enumType = Enum and Enum.DamageMeterType and Enum.DamageMeterType.DamageDone or 0
        else
            enumType = Enum and Enum.DamageMeterType and Enum.DamageMeterType.HealingDone or 2
        end

        local spellSource = self:CallSpellAPI(enumType, guid)
        if spellSource and spellSource.combatSpells and #spellSource.combatSpells > 0 then
            local spells = spellSource.combatSpells
            local result = {}
            for i, spell in ipairs(spells) do
                -- Resolve spell name+icon like other meters: C_Spell.GetSpellInfo directly
                local spellName, spellIcon
                local sid = spell.spellID
                if sid and C_Spell and C_Spell.GetSpellInfo then
                    local si = C_Spell.GetSpellInfo(sid)
                    if si then
                        spellName = si.name
                        spellIcon = si.iconID
                    end
                end
                if not spellName and spell.combatSpellDetails then
                    spellName = spell.combatSpellDetails.unitName
                    spellIcon = spellIcon or spell.combatSpellDetails.specIconID
                end
                result[i] = {
                    spellId = sid,
                    name = spellName or ("Spell " .. i),
                    icon = spellIcon or "Interface\\Icons\\INV_Misc_QuestionMark",
                    amount = spell.totalAmount,         -- may be SecretValue
                    perSecond = spell.amountPerSecond,   -- may be SecretValue
                    isSecret = issecretvalue and issecretvalue(spell.totalAmount) or false,
                    -- Extra C_DamageMeter detail surfaced in the spell tooltip.
                    overkill = spell.overkillAmount,
                    -- Tested later; a secret boolean cannot be.
                    isAvoidable = not (issecretvalue and issecretvalue(spell.isAvoidable)) and spell.isAvoidable,
                    isDeadly = not (issecretvalue and issecretvalue(spell.isDeadly)) and spell.isDeadly,
                    _apiSpell = spell,
                }
            end
            return result, true  -- true = from API
        end
    end

    -- Fallback: actor.abilities from Database (Classic, or Retail without API data)
    if actor.abilities and next(actor.abilities) then
        local key = isDamage and "damage" or "healing"
        local sorted = {}
        for _, ability in pairs(actor.abilities) do
            if (ability[key] or 0) > 0 then
                sorted[#sorted + 1] = {
                    spellId = ability.spellId,
                    name = ability.name,
                    icon = ability.icon,
                    amount = ability[key] or 0,
                    perSecond = (ability[key] or 0) / math.max(GetDuration(), 1),
                    isSecret = false,
                    hits = isDamage and (ability.damageHits or 0) or (ability.healingHits or 0),
                    crits = isDamage and (ability.damageCrits or 0) or (ability.healingCrits or 0),
                    ticks = isDamage and (ability.damageTicks or 0) or 0,
                    overhealing = not isDamage and (ability.overhealing or 0) or nil,
                    healing = not isDamage and (ability.healing or 0) or nil,
                    _raw = ability,
                }
            end
        end
        table.sort(sorted, function(a, b) return (a.amount or 0) > (b.amount or 0) end)
        return sorted, false  -- false = from DB
    end

    return nil, false
end

--- SPELL LIST (shared by damage and healing tabs) ---
function DetailWindow:ShowSpellList(isDamage)
    local actor = self.currentActor
    if not actor then
        self:ShowEmptyMessage(isDamage and "No damage data" or "No healing data")
        return
    end

    local spells, fromAPI = self:GetSpellsFromAPI(actor, isDamage)
    if not spells or #spells == 0 then
        self:ShowEmptyMessage(isDamage and "No damage data" or "No healing data")
        return
    end

    local duration = GetDuration()
    -- v2.4.25 (revert of 2.4.24): per the Blizzard meter behavior
    -- in the reference parser, per-spell DPS is read DIRECTLY from
    -- spell.amountPerSecond (the C_DamageMeter API value) — no
    -- "amount / sessionDuration" division. Our 2.4.24 override was
    -- wrong: it deviated from how every other meter reads the API.
    local contentWidth = self.content:GetWidth() or 380
    local yOffset = 0
    local barColor = isDamage and COLORS.dmgBar or COLORS.healBar
    local accentColor = isDamage and {0.90, 0.25, 0.20, 0.8} or {0.20, 0.90, 0.30, 0.8}
    local nFmt = (EDM.db and EDM.db.profile.display and EDM.db.profile.display.numberFormat) or "SHORT"
    local function Abbr(v)
        if v == nil then return "0" end
        local n = Utils.ResolveNumber(v)
        return Utils.FormatNumber(n, nFmt)
    end

    -- For non-secret: compute total and max for bar proportions
    local total = 1
    local maxVal = 1
    if not spells[1].isSecret then
        total = 0
        for _, sp in ipairs(spells) do total = total + (sp.amount or 0) end
        if total == 0 then total = 1 end
        maxVal = math.max(spells[1].amount or 0, 1)
    end

    for i, spell in ipairs(spells) do
        if i > MAX_BARS then break end

        local bar = self:GetAbilityBar(i)
        bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT", self.scrollChild, "TOPLEFT", 0, -yOffset)
        bar:SetWidth(contentWidth - 4)

        -- Icon
        local spellInfo = Utils.GetSpellInfo(spell.spellId)
        bar.icon:SetTexture(spellInfo and spellInfo.icon or spell.icon or "Interface\\Icons\\INV_Misc_QuestionMark")

        -- Name
        bar.name:SetText(spell.name or L("Unknown"))

        -- New layout:
        --   value (top-right, big) : amount only, e.g. "41K"
        --   percent (bottom-right) : "687 DPS · 26.1%" combined
        --   subText (bottom-left)  : hits / crits / OH
        -- Cleaner read order: eye lands on the big number first, then
        -- the rate+share line gives detail.
        local psLabel = isDamage and "DPS" or "HPS"

        if spell.isSecret then
            -- SecretValue path: pass both amount and perSecond straight
            -- through Abbr (which resolves SecretValues via Blizzard's
            -- AbbreviateNumbers). Same pattern as the reference meter.
            bar.subText:SetText("")
            bar.value:SetText(Abbr(spell.amount))
            bar.percent:SetText(Abbr(spell.perSecond) .. " " .. psLabel)
            bar.statusBar:SetMinMaxValues(0, 1)
            bar.statusBar:SetValue(math.max(0.05, 1.0 - (i - 1) * 0.08))
        else
            -- Plain values — read the API rate directly (the reference meter pattern).
            local amount = spell.amount or 0
            local perSec = spell.perSecond or 0

            -- Sub text (hits / crits / overhealing). Crit% uses DIRECT hits only
            -- (DoT ticks can't crit); ticks are shown separately so hybrids like
            -- Fireball read a correct crit rate.
            if spell.hits and spell.hits > 0 then
                local ticks = spell.ticks or 0
                local directHits = spell.hits - ticks
                if directHits < 0 then directHits = 0 end
                local critPct = directHits > 0 and ((spell.crits or 0) / directHits * 100) or 0
                local dotSuffix = ticks > 0 and string.format(" · %d dot", ticks) or ""
                if not isDamage and spell.overhealing then
                    local totalHeal = (spell.healing or amount) + spell.overhealing
                    local ohPct = totalHeal > 0 and (spell.overhealing / totalHeal * 100) or 0
                    bar.subText:SetText(string.format("%d %s · %d %s (%.0f%%) · OH %.0f%%",
                        directHits, L("hits"), spell.crits or 0, L("crit"), critPct, ohPct))
                else
                    bar.subText:SetText(string.format("%d %s · %d %s (%.0f%%)%s",
                        directHits, L("hits"), spell.crits or 0, L("crit"), critPct, dotSuffix))
                end
            else
                bar.subText:SetText("")
            end

            local pct = (amount / total) * 100
            bar.value:SetText(Abbr(amount))
            -- DPS is always rounded — Utils.FormatNumber already calls
            -- Utils.ResolveNumber under the hood, which (post-fix) returns
            -- clean integers even for tainted values.
            bar.percent:SetText(string.format("%s %s · %.1f%%", Abbr(perSec), psLabel, pct))

            bar.statusBar:SetMinMaxValues(0, 1)
            bar.statusBar:SetValue(amount / maxVal)
        end

        bar.statusBar:SetStatusBarColor(barColor[1], barColor[2], barColor[3], barColor[4])
        bar.accentStrip:SetColorTexture(accentColor[1], accentColor[2], accentColor[3], accentColor[4])

        -- Rank badge for top 3 (gold / silver / bronze)
        if i <= 3 and bar.rankBadge then
            local rankColors = {
                { 1.00, 0.85, 0.20 }, -- gold
                { 0.82, 0.82, 0.88 }, -- silver
                { 0.85, 0.55, 0.28 }, -- bronze
            }
            local rc = rankColors[i]
            bar.rankBadge:SetColorTexture(rc[1], rc[2], rc[3], 1)
            bar.rankBadge:Show()
            bar.rankBadgeText:SetText(tostring(i))
            bar.rankBadgeText:Show()
        end

        -- Tooltip and click for spells.
        if spell._raw then
            -- CLEU/database spell: full breakdown tooltip + click-through panel.
            local ref = spell._raw
            local durRef = duration
            bar:SetScript("OnEnter", function(self) DetailWindow:ShowSpellTooltip(self, ref, isDamage, durRef) end)
            bar:SetScript("OnLeave", function() GameTooltip:Hide() end)
            bar:SetScript("OnClick", function() DetailWindow:ShowSpellDetail(ref, isDamage, durRef) end)
        elseif spell._apiSpell then
            -- Retail C_DamageMeter spell: show the detail the API exposes
            -- (total, rate, share, overkill, flags) — previously these rows had
            -- no tooltip at all.
            local apiRef = spell
            local durRef = duration
            local totalRef = total
            bar:SetScript("OnEnter", function(self) DetailWindow:ShowApiSpellTooltip(self, apiRef, isDamage, totalRef, durRef) end)
            bar:SetScript("OnLeave", function() GameTooltip:Hide() end)
            -- Click opens the full detail panel when our CLEU parser has rich
            -- data for this spell (PvE Retail); otherwise the API gives nothing
            -- extra to drill into, so the click is a no-op.
            bar:SetScript("OnClick", function()
                local a = DetailWindow.currentActor
                local ab = a and a.abilities and apiRef.spellId and a.abilities[apiRef.spellId]
                if ab and (ab.damageHits or 0) > 0 then
                    DetailWindow:ShowSpellDetail(ab, isDamage, durRef)
                end
            end)
        else
            bar:SetScript("OnEnter", nil)
            bar:SetScript("OnLeave", nil)
            bar:SetScript("OnClick", nil)
        end

        yOffset = yOffset + BAR_HEIGHT + BAR_SPACING
    end

    self.scrollChild:SetHeight(math.max(yOffset, 1))
end

function DetailWindow:ShowDamageAbilities()
    self:ShowSpellList(true)
end

function DetailWindow:ShowHealingAbilities()
    self:ShowSpellList(false)
end

-- Targets tab
function DetailWindow:ShowTargets()
    local actor = self.currentActor
    if not actor then
        self:ShowEmptyMessage("No actor data")
        return
    end

    -- Build the target list. Prefer the database (Classic + Retail PvE with
    -- CLEU), but on Retail PvE/PvP without CLEU we have to invert the
    -- C_DamageMeter EnemyDamageTaken view: each enemy session has
    -- combatSources listing the players who damaged it. Walking that and
    -- matching this actor's GUID gives us "what targets did THIS player
    -- damage and for how much".
    local sorted = {}
    local hasDBTargets = actor.targets and next(actor.targets) ~= nil

    if hasDBTargets then
        for _, target in pairs(actor.targets) do
            sorted[#sorted + 1] = target
        end
    elseif EDM.useMeterAPI then
        local api = self:GetTargetsFromAPI(actor)
        for i = 1, #api do sorted[#sorted + 1] = api[i] end
    end

    if #sorted == 0 then
        self:ShowEmptyMessage("No target data available")
        return
    end

    table.sort(sorted, function(a, b) return (a.damage or 0) > (b.damage or 0) end)

    local total = 0
    for _, t in ipairs(sorted) do total = total + (t.damage or 0) end
    if total == 0 then total = 1 end
    local maxVal = math.max(sorted[1] and (sorted[1].damage or 0) or 0, 1)
    local contentWidth = self.content:GetWidth() or 380
    local yOffset = 0

    for i, target in ipairs(sorted) do
        if i > MAX_BARS then break end

        local bar = self:GetAbilityBar(i)
        bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT", self.scrollChild, "TOPLEFT", 0, -yOffset)
        bar:SetWidth(contentWidth - 4)

        bar.icon:SetTexture("Interface\\Icons\\Ability_Creature_Cursed_02")
        bar.name:SetText(target.name or L("Unknown"))
        -- Hit count is only available via DB (CLEU). EnemyDamageTaken-derived
        -- entries have no hit count — show duration estimate instead so the
        -- row isn't visually empty.
        if target.hits and target.hits > 0 then
            bar.subText:SetText(string.format("%d %s", target.hits, L("hits")))
        else
            bar.subText:SetText("")
        end

        local dmgVal = target.damage or 0
        local pct = (dmgVal / total) * 100
        local dur = GetDuration()
        local dps = dur > 0 and (dmgVal / dur) or 0

        bar.value:SetText(Utils.FormatNumber(dmgVal))
        bar.percent:SetText(string.format("%s DPS · %.1f%%", Utils.FormatNumber(dps), pct))

        bar.statusBar:SetValue(dmgVal / maxVal)
        bar.statusBar:SetStatusBarColor(COLORS.targetBar[1], COLORS.targetBar[2], COLORS.targetBar[3], COLORS.targetBar[4])
        bar.accentStrip:SetColorTexture(0.90, 0.60, 0.15, 0.8)

        -- Top 3 enemy targets get the rank badge too.
        if i <= 3 and bar.rankBadge then
            local rankColors = {
                { 1.00, 0.85, 0.20 }, { 0.82, 0.82, 0.88 }, { 0.85, 0.55, 0.28 },
            }
            local rc = rankColors[i]
            bar.rankBadge:SetColorTexture(rc[1], rc[2], rc[3], 1)
            bar.rankBadge:Show()
            bar.rankBadgeText:SetText(tostring(i))
            bar.rankBadgeText:Show()
        end

        -- Simple tooltip for targets
        local ref = target
        bar:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(ref.name or L("Unknown"), 1, 0.8, 0.3)
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine(L("Damage") .. ":", Utils.FormatNumber(ref.damage or 0), 0.7, 0.7, 0.7, 1, 0.5, 0.5)
            if ref.hits then
                GameTooltip:AddDoubleLine(L("Hits") .. ":", tostring(ref.hits), 0.7, 0.7, 0.7, 1, 1, 1)
            end
            GameTooltip:Show()
        end)
        bar:SetScript("OnLeave", function() GameTooltip:Hide() end)
        bar:SetScript("OnClick", nil)

        yOffset = yOffset + BAR_HEIGHT + BAR_SPACING
    end

    self.scrollChild:SetHeight(math.max(yOffset, 1))
end

-- Avoidance tab — how incoming attacks on a tank resolved, per attacker.
-- Mirrors the reference's avoidance view: one row per mob plus an overall
-- row, each showing dodge/parry/block/absorb rates over all swings taken.
function DetailWindow:ShowAvoidance()
    local actor = self.currentActor
    if not actor then
        self:ShowEmptyMessage(L("No actor data") or "No actor data")
        return
    end
    if not actor.avoidance or not actor.avoidance.overall then
        self:ShowEmptyMessage(L("Avoidance is tracked for tanks only")
            or "Avoidance is tracked for tanks only")
        return
    end

    -- Overall first, then each attacker sorted by attacks received.
    local rows = { { name = L("Overall") or "Overall", t = actor.avoidance.overall, isOverall = true } }
    local mobs = {}
    for mobName, t in pairs(actor.avoidance) do
        if mobName ~= "overall" then
            mobs[#mobs + 1] = { name = mobName, t = t }
        end
    end
    table.sort(mobs, function(a, b) return (a.t.ALL or 0) > (b.t.ALL or 0) end)
    for _, m in ipairs(mobs) do rows[#rows + 1] = m end

    local maxAll = math.max(actor.avoidance.overall.ALL or 0, 1)
    local contentWidth = self.content:GetWidth() or 380
    local yOffset = 0

    for i, row in ipairs(rows) do
        if i > MAX_BARS then break end
        local t = row.t
        -- "Swings" = every incoming attack, landed or not. Avoided ones are
        -- the three the reference counts; everything else got through.
        local avoided = (t.DODGE or 0) + (t.PARRY or 0) + (t.FULL_ABSORBED or 0)
        local swings = (t.ALL or 0) + (t.DODGE or 0) + (t.PARRY or 0)
        if swings < 1 then swings = 1 end
        local avoidPct = avoided / swings * 100

        local bar = self:GetAbilityBar(i)
        bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT", self.scrollChild, "TOPLEFT", 0, -yOffset)
        bar:SetWidth(contentWidth - 4)

        bar.icon:SetTexture(row.isOverall and "Interface\\Icons\\Ability_Warrior_ShieldWall"
            or "Interface\\Icons\\Ability_Creature_Cursed_02")
        bar.name:SetText(row.name)
        bar.subText:SetText(string.format("%s %d  ·  %s %d  ·  %s %d",
            L("Dodge") or "Dodge", t.DODGE or 0,
            L("Parry") or "Parry", t.PARRY or 0,
            L("Block") or "Block", t.BLOCKED_HITS or 0))
        bar.value:SetText(string.format("%.1f%%", avoidPct))
        bar.percent:SetText(string.format("%d %s", swings, L("Swings") or "swings"))

        bar.statusBar:SetValue(math.min(1, (t.ALL or 0) / maxAll))
        bar.statusBar:SetStatusBarColor(0.35, 0.62, 0.95, 0.85)
        bar.accentStrip:SetColorTexture(0.45, 0.75, 1.00, 0.8)
        if bar.rankBadge then bar.rankBadge:Hide() end
        if bar.rankBadgeText then bar.rankBadgeText:Hide() end

        local ref, refSwings = t, swings
        bar:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(row.name, 0.5, 0.8, 1)
            GameTooltip:AddLine(" ")
            local function line(label, count, amount)
                if (count or 0) <= 0 then return end
                local txt = string.format("%d (%.1f%%)", count, count / refSwings * 100)
                if amount and amount > 0 then
                    txt = txt .. "  " .. Utils.FormatNumber(amount)
                end
                GameTooltip:AddDoubleLine(label, txt, 0.7, 0.7, 0.7, 1, 1, 1)
            end
            GameTooltip:AddDoubleLine(L("Swings") or "Swings", tostring(refSwings), 0.7, 0.7, 0.7, 1, 1, 1)
            line(L("Dodge") or "Dodge", ref.DODGE)
            line(L("Parry") or "Parry", ref.PARRY)
            line(L("Block") or "Block", ref.BLOCKED_HITS, ref.BLOCKED_AMT)
            line(L("Fully Absorbed") or "Fully Absorbed", ref.FULL_ABSORBED, ref.FULL_ABSORB_AMT)
            line(L("Partially Absorbed") or "Partially Absorbed", ref.PARTIAL_ABSORBED, ref.PARTIAL_ABSORB_AMT)
            line(L("Full Hits") or "Full Hits", ref.FULL_HIT, ref.FULL_HIT_AMT)
            GameTooltip:Show()
        end)
        bar:SetScript("OnLeave", function() GameTooltip:Hide() end)
        bar:SetScript("OnClick", nil)

        yOffset = yOffset + BAR_HEIGHT + BAR_SPACING
    end

    self.scrollChild:SetHeight(math.max(yOffset, 1))
end

-- Damage taken tab
function DetailWindow:ShowDamageTaken()
    local actor = self.currentActor
    if not actor then
        self:ShowEmptyMessage("No damage taken data")
        return
    end

    local duration = GetDuration()
    local contentWidth = self.content:GetWidth() or 380
    local yOffset = 0
    local barIndex = 0

    -- Try C_DamageMeter for damage taken spell breakdown (Retail)
    local apiSpells
    local guid = self.secretGUID or actor.guid
    if EDM.useMeterAPI and C_DamageMeter and C_DamageMeter.GetCombatSessionSourceFromType and guid
       and not (issecretvalue and issecretvalue(guid)) then
        local DMT = Enum and Enum.DamageMeterType or {}
        local dtEnum = DMT.DamageTaken
        if dtEnum then
            local ok, spellSource = pcall(self.CallSpellAPI, self, dtEnum, guid)
            if ok and spellSource and spellSource.combatSpells and #spellSource.combatSpells > 0 then
                apiSpells = spellSource.combatSpells
            end
        end
    end

    if apiSpells and #apiSpells > 0 then
        -- Show damage taken spells from C_DamageMeter
        local spellTotal = 0
        local entries = {}
        for si = 1, math.min(MAX_BARS, #apiSpells) do
            local sp = apiSpells[si]
            local spellName, spellIcon
            local sid = sp.spellID
            if sid and C_Spell and C_Spell.GetSpellInfo then
                local spInfo = C_Spell.GetSpellInfo(sid)
                if spInfo then spellName = spInfo.name; spellIcon = spInfo.iconID end
            end
            if not spellName and sp.combatSpellDetails then
                spellName = sp.combatSpellDetails.unitName
                spellIcon = spellIcon or sp.combatSpellDetails.specIconID
            end
            local amt = tonumber(sp.totalAmount) or 0
            local ps = tonumber(sp.amountPerSecond) or 0
            spellTotal = spellTotal + amt
            entries[#entries + 1] = {
                name = spellName or ("Spell " .. si),
                icon = spellIcon or 136243,
                amount = amt,
                perSecond = ps,
            }
        end

        local maxVal = entries[1] and entries[1].amount or 1
        if maxVal <= 0 then maxVal = 1 end

        for i, entry in ipairs(entries) do
            barIndex = barIndex + 1
            local bar = self:GetAbilityBar(barIndex)
            bar:ClearAllPoints()
            bar:SetPoint("TOPLEFT", self.scrollChild, "TOPLEFT", 0, -yOffset)
            bar:SetWidth(contentWidth - 4)

            bar.icon:SetTexture(entry.icon or "Interface\\Icons\\Ability_Creature_Cursed_02")
            bar.name:SetText(entry.name)
            bar.subText:SetText("")
            local pct = spellTotal > 0 and ((entry.amount / spellTotal) * 100) or 0
            bar.value:SetText(string.format("%s (%.1f%%)", Utils.FormatNumber(entry.amount), pct))
            bar.percent:SetText(Utils.FormatNumber(entry.perSecond) .. " DPS")

            bar.statusBar:SetValue(entry.amount / maxVal)
            bar.statusBar:SetStatusBarColor(COLORS.dtakenBar[1], COLORS.dtakenBar[2], COLORS.dtakenBar[3], COLORS.dtakenBar[4])
            bar.accentStrip:SetColorTexture(0.85, 0.25, 0.20, 0.7)
            bar:SetScript("OnEnter", nil)
            bar:SetScript("OnLeave", nil)
            bar:SetScript("OnClick", nil)
            yOffset = yOffset + BAR_HEIGHT + BAR_SPACING
        end

        self.scrollChild:SetHeight(math.max(yOffset, 1))
        return
    end

    -- Fallback: Database damage taken data
    local dtaken = actor.damageTaken or 0
    if dtaken > 0 then
        barIndex = barIndex + 1
        local bar = self:GetAbilityBar(barIndex)
        bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT", self.scrollChild, "TOPLEFT", 0, -yOffset)
        bar:SetWidth(contentWidth - 4)

        bar.icon:SetTexture("Interface\\Icons\\Ability_Warrior_Bloodbath")
        bar.name:SetText("|cffff6666" .. L("Total Damage Taken") .. "|r")
        bar.subText:SetText(string.format("%.1f DTPS", dtaken / duration))
        bar.value:SetText(Utils.FormatNumber(dtaken))
        bar.percent:SetText("100%")

        bar.statusBar:SetValue(1)
        bar.statusBar:SetStatusBarColor(0.65, 0.18, 0.18, 0.6)
        bar.accentStrip:SetColorTexture(0.90, 0.20, 0.20, 0.9)
        bar:SetScript("OnEnter", nil)
        bar:SetScript("OnLeave", nil)
        bar:SetScript("OnClick", nil)
        yOffset = yOffset + BAR_HEIGHT + BAR_SPACING + 4
    end

    local sorted = {}
    if actor.sources then
        for _, source in pairs(actor.sources) do
            if (source.damage or 0) > 0 then
                sorted[#sorted + 1] = source
            end
        end
    end
    table.sort(sorted, function(a, b) return (a.damage or 0) > (b.damage or 0) end)

    if #sorted == 0 and dtaken == 0 then
        self:ShowEmptyMessage("No damage taken data")
        return
    end

    local total = math.max(dtaken, 1)
    local maxVal = math.max(sorted[1] and (sorted[1].damage or 0) or 0, 1)

    for i, source in ipairs(sorted) do
        if i > MAX_BARS then break end
        barIndex = barIndex + 1
        local bar = self:GetAbilityBar(barIndex)
        bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT", self.scrollChild, "TOPLEFT", 0, -yOffset)
        bar:SetWidth(contentWidth - 4)

        bar.icon:SetTexture("Interface\\Icons\\Ability_Creature_Cursed_02")
        bar.name:SetText(source.name or L("Unknown"))
        bar.subText:SetText(string.format("%d %s", source.hits or 0, L("hits")))
        bar.value:SetText(Utils.FormatNumber(source.damage or 0))
        local pct = ((source.damage or 0) / total) * 100
        bar.percent:SetText(string.format("%.1f%%", pct))
        bar.statusBar:SetValue((source.damage or 0) / maxVal)
        bar.statusBar:SetStatusBarColor(COLORS.dtakenBar[1], COLORS.dtakenBar[2], COLORS.dtakenBar[3], COLORS.dtakenBar[4])
        bar.accentStrip:SetColorTexture(0.85, 0.25, 0.20, 0.7)

        local ref = source
        bar:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(ref.name or L("Unknown"), 1, 0.3, 0.3)
            GameTooltip:AddDoubleLine(L("Damage") .. ":", Utils.FormatNumber(ref.damage or 0), 0.7, 0.7, 0.7, 1, 0.5, 0.5)
            GameTooltip:AddDoubleLine(L("Hits") .. ":", tostring(ref.hits or 0), 0.7, 0.7, 0.7, 1, 1, 1)
            GameTooltip:Show()
        end)
        bar:SetScript("OnLeave", function() GameTooltip:Hide() end)
        bar:SetScript("OnClick", nil)
        yOffset = yOffset + BAR_HEIGHT + BAR_SPACING
    end

    self.scrollChild:SetHeight(math.max(yOffset, 1))
end

function DetailWindow:ShowEmptyMessage(text)
    local bar = self:GetAbilityBar(1)
    bar:ClearAllPoints()
    bar:SetPoint("CENTER", self.scrollChild, "CENTER", 0, 0)
    bar:SetSize(200, 30)
    bar.icon:SetTexture("")
    bar.iconFrame:Hide()
    bar.name:SetText("")
    bar.subText:SetText("")
    bar.value:SetText("")
    bar.percent:SetText("|cff888888" .. text .. "|r")
    bar.percent:SetPoint("CENTER", bar, "CENTER")
    bar.statusBar:SetValue(0)
    bar.accentStrip:Hide()
    bar:SetScript("OnEnter", nil)
    bar:SetScript("OnLeave", nil)
    bar:SetScript("OnClick", nil)
    self.scrollChild:SetHeight(40)
end

-- Spell tooltip (on hover)
function DetailWindow:ShowSpellTooltip(bar, ability, isDamage, duration)
    if not ability then return end
    duration = duration or 1

    GameTooltip:SetOwner(bar, "ANCHOR_RIGHT")
    GameTooltip:AddLine(ability.name or L("Unknown"), 1, 1, 1)
    GameTooltip:AddLine(" ")

    if isDamage then
        local dmg = ability.damage or 0
        local dps = dmg / duration
        local hits = ability.damageHits or 0
        -- Crit% over DIRECT hits only (DoT ticks can't crit).
        local directHits, crits, critPct, ticks = EDM.Database.GetDamageCritStats(ability)
        local avg = hits > 0 and (dmg / hits) or 0

        GameTooltip:AddDoubleLine(L("Total Damage:"), Utils.FormatNumber(dmg), 0.7, 0.7, 0.7, 1, 0.5, 0.5)
        GameTooltip:AddDoubleLine("DPS:", Utils.FormatNumber(dps), 0.7, 0.7, 0.7, 1, 1, 1)

        -- No combat log on 12.0: hit counts and averages do not exist rather
        -- than being zero. See the note in ShowSpellDetail.
        if not EDM.hasCombatLog then
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine(L("Max Hit / Hits / Crits") .. ":",
                L("No combat log for addons in 12.0") or "No combat log for addons in 12.0",
                0.7, 0.7, 0.7, 0.65, 0.65, 0.70)
            GameTooltip:Show()
            return
        end

        GameTooltip:AddDoubleLine(L("Hits") .. ":", tostring(directHits), 0.7, 0.7, 0.7, 1, 1, 1)
        if ticks > 0 then
            GameTooltip:AddDoubleLine(L("DoT Ticks") .. ":", tostring(ticks), 0.7, 0.7, 0.7, 0.7, 0.85, 1)
        end
        GameTooltip:AddDoubleLine(L("Crits") .. ":", string.format("%d (%.1f%%)", crits, critPct), 0.7, 0.7, 0.7, 1, 0.8, 0.2)
        GameTooltip:AddDoubleLine(L("Average") .. ":", Utils.FormatNumber(avg), 0.7, 0.7, 0.7, 1, 1, 1)

        -- Normal vs Crit breakdown (avg / min–max per category)
        -- plus damage-per-cast when we know how often the spell was cast.
        local castCount = 0
        local curActor = DetailWindow.currentActor
        if curActor and curActor.castSpells and ability.spellId then
            local cs = curActor.castSpells[ability.spellId]
            if cs then castCount = cs.count or 0 end
        end
        local bd = EDM.Database.GetDamageBreakdown(ability, castCount)
        if bd.casts > 0 then
            GameTooltip:AddDoubleLine(L("Casts") .. ":", tostring(bd.casts), 0.7, 0.7, 0.7, 1, 1, 1)
            GameTooltip:AddDoubleLine(L("Per Cast") .. ":", Utils.FormatNumber(bd.perCast), 0.7, 0.7, 0.7, 0.7, 0.9, 1)
        end
        if bd.normalHits > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L("Normal Hits"), 0.85, 0.85, 0.9)
            GameTooltip:AddDoubleLine("  " .. L("Count / Avg") .. ":", string.format("%d  /  %s", bd.normalHits, Utils.FormatNumber(bd.normalAvg)), 0.7, 0.7, 0.7, 1, 1, 1)
            GameTooltip:AddDoubleLine("  " .. L("Min - Max") .. ":", string.format("%s - %s", Utils.FormatNumber(bd.normalMin), Utils.FormatNumber(bd.normalMax)), 0.7, 0.7, 0.7, 0.8, 0.9, 0.8)
        end
        if bd.critHits > 0 then
            GameTooltip:AddLine(L("Critical Hits"), 1, 0.82, 0.2)
            GameTooltip:AddDoubleLine("  " .. L("Count / Avg") .. ":", string.format("%d  /  %s", bd.critHits, Utils.FormatNumber(bd.critAvg)), 0.7, 0.7, 0.7, 1, 0.85, 0.3)
            GameTooltip:AddDoubleLine("  " .. L("Min - Max") .. ":", string.format("%s - %s", Utils.FormatNumber(bd.critMin), Utils.FormatNumber(bd.critMax)), 0.7, 0.7, 0.7, 1, 0.85, 0.3)
        end

        -- Miss breakdown
        if ability.misses then
            local totalMisses = 0
            for _, count in pairs(ability.misses) do totalMisses = totalMisses + count end
            if totalMisses > 0 then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(L("Misses:"), 0.9, 0.6, 0.2)
                for missType, count in pairs(ability.misses) do
                    if count > 0 then
                        GameTooltip:AddDoubleLine(missType, count, 0.6, 0.6, 0.6, 1, 0.5, 0.5)
                    end
                end
            end
        end
    else
        local heal = ability.healing or 0
        local hps = heal / duration
        local hits = ability.healingHits or 0
        local crits = ability.healingCrits or 0
        local critPct = hits > 0 and ((crits / hits) * 100) or 0
        local oh = ability.overhealing or 0
        local totalH = heal + oh
        local ohPct = totalH > 0 and ((oh / totalH) * 100) or 0

        GameTooltip:AddDoubleLine(L("Effective Healing") .. ":", Utils.FormatNumber(heal), 0.7, 0.7, 0.7, 0.5, 1, 0.5)
        GameTooltip:AddDoubleLine(L("Overhealing") .. ":", string.format("%s (%.1f%%)", Utils.FormatNumber(oh), ohPct), 0.7, 0.7, 0.7, 0.7, 0.7, 0.7)
        GameTooltip:AddDoubleLine("HPS:", Utils.FormatNumber(hps), 0.7, 0.7, 0.7, 1, 1, 1)
        GameTooltip:AddDoubleLine(L("Hits") .. ":", tostring(hits), 0.7, 0.7, 0.7, 1, 1, 1)
        GameTooltip:AddDoubleLine(L("Crits") .. ":", string.format("%d (%.1f%%)", crits, critPct), 0.7, 0.7, 0.7, 1, 0.8, 0.2)
    end

    -- Targets hit
    if ability.targets and next(ability.targets) then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L("Targets:"), 0.9, 0.7, 0.3)
        local sortedT = {}
        for _, t in pairs(ability.targets) do sortedT[#sortedT + 1] = t end
        table.sort(sortedT, function(a, b)
            local aV = isDamage and (a.damage or 0) or (a.healing or 0)
            local bV = isDamage and (b.damage or 0) or (b.healing or 0)
            return aV > bV
        end)
        for j = 1, math.min(5, #sortedT) do
            local t = sortedT[j]
            local val = isDamage and (t.damage or 0) or (t.healing or 0)
            GameTooltip:AddDoubleLine(t.name or "Unknown", Utils.FormatNumber(val), 0.6, 0.6, 0.6, 1, 1, 1)
        end
        if #sortedT > 5 then
            GameTooltip:AddLine(string.format(L("... +%d more"), #sortedT - 5), 0.5, 0.5, 0.5)
        end
    end

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("|cff66ff66" .. L("Click") .. "|r " .. L("for detailed breakdown"), 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

-- Tooltip for Retail (C_DamageMeter) spells. The Blizzard API exposes less
-- per-spell detail than CLEU (no normal/crit split or hit counts), so we show
-- what it does give: total, rate, share, overkill, cast info and flags.
function DetailWindow:ShowApiSpellTooltip(bar, spell, isDamage, total, duration)
    if not spell then return end
    duration = duration or 1

    -- SecretValue-safe number formatter (amounts can be tainted in PvP).
    local function fmt(v)
        if v == nil then return "0" end
        if issecretvalue and issecretvalue(v) then
            -- Rebuild to a plain number first: AbbreviateNumbers doesn't
            -- round below 1000 (raw-float spam like "186.56896551724").
            local n = Utils.ResolveNumber(v)
            if n and n > 0 then return Utils.FormatNumber(n) end
            return Utils.AbbreviateSecret(v)
        end
        return Utils.FormatNumber(v)
    end
    local function plain(v)
        if v == nil or (issecretvalue and issecretvalue(v)) then return nil end
        return tonumber(tostring(v))
    end

    GameTooltip:SetOwner(bar, "ANCHOR_RIGHT")
    GameTooltip:AddLine(spell.name or L("Unknown"), 1, 1, 1)
    GameTooltip:AddLine(" ")

    GameTooltip:AddDoubleLine(isDamage and (L("Total Damage:") or "Total Damage:") or (L("Total Healing:") or "Total Healing:"),
        fmt(spell.amount), 0.7, 0.7, 0.7, 1, 1, 1)
    GameTooltip:AddDoubleLine(isDamage and "DPS:" or "HPS:", fmt(spell.perSecond), 0.7, 0.7, 0.7, 1, 1, 1)

    local plainAmt = plain(spell.amount)
    if plainAmt and total and total > 0 then
        GameTooltip:AddDoubleLine(L("Share:") or "Share:", string.format("%.1f%%", plainAmt / total * 100), 0.7, 0.7, 0.7, 1, 1, 1)
    end

    local plainOk = plain(spell.overkill)
    if plainOk and plainOk > 0 then
        GameTooltip:AddDoubleLine(L("Overkill:") or "Overkill:", fmt(spell.overkill), 0.7, 0.7, 0.7, 1, 0.5, 0.4)
    end

    -- Cast info if CLEU cast tracking has data for this spell (PvE Retail).
    local curActor = DetailWindow.currentActor
    if curActor and curActor.castSpells and spell.spellId then
        local cs = curActor.castSpells[spell.spellId]
        if cs and (cs.count or 0) > 0 then
            GameTooltip:AddDoubleLine(L("Casts:") or "Casts:", tostring(cs.count), 0.7, 0.7, 0.7, 1, 1, 1)
            if plainAmt then
                GameTooltip:AddDoubleLine(L("Per Cast:") or "Per Cast:", fmt(plainAmt / cs.count), 0.7, 0.7, 0.7, 0.7, 0.9, 1)
            end
        end
    end

    -- Enrich with the full CLEU breakdown (normal/crit split, min–max) when our
    -- parser recorded this spell — the Blizzard meter API doesn't expose it, so
    -- in PvE this gives Retail the same depth as Classic. Totals above stay from
    -- C_DamageMeter so the tooltip matches the bars.
    if curActor and curActor.abilities and spell.spellId then
        local ab = curActor.abilities[spell.spellId]
        if ab and (ab.damageHits or 0) > 0 then
            local directHits, crits, critPct, ticks = EDM.Database.GetDamageCritStats(ab)
            local bd = EDM.Database.GetDamageBreakdown(ab)
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine(L("Hits:") or "Hits:",
                ticks > 0 and string.format("%d (+%d dot)", directHits, ticks) or tostring(directHits),
                0.7, 0.7, 0.7, 1, 1, 1)
            GameTooltip:AddDoubleLine(L("Crits:") or "Crits:",
                string.format("%d (%.1f%%)", crits, critPct), 0.7, 0.7, 0.7, 1, 0.82, 0.25)
            if bd.normalHits > 0 then
                GameTooltip:AddDoubleLine((L("Normal Avg") or "Normal Avg") .. ":",
                    string.format("%s  (%s - %s)", fmt(bd.normalAvg), fmt(bd.normalMin), fmt(bd.normalMax)),
                    0.7, 0.7, 0.7, 0.85, 0.9, 0.85)
            end
            if bd.critHits > 0 then
                GameTooltip:AddDoubleLine((L("Crit Avg") or "Crit Avg") .. ":",
                    string.format("|cffffd23a%s  (%s - %s)|r", fmt(bd.critAvg), fmt(bd.critMin), fmt(bd.critMax)),
                    0.7, 0.7, 0.7, 1, 1, 1)
            end
        end
    end

    if spell.isAvoidable then
        GameTooltip:AddLine(L("Avoidable") or "Avoidable", 1, 0.6, 0.2)
    end
    if spell.isDeadly then
        GameTooltip:AddLine(L("Deadly") or "Deadly", 1, 0.3, 0.3)
    end

    GameTooltip:Show()
end

--- SPELL DETAIL POPUP ---
function DetailWindow:CreateSpellDetailFrame()
    if self.spellDetailFrame then return end

    local f = CreateFrame("Frame", "EDMSpellDetailFrame", UIParent, "BackdropTemplate")
    f:SetSize(380, 380)
    f:SetPoint("CENTER", 300, 0)
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(30)
    f:SetMovable(true)
    f:SetResizable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:SetResizeBounds(320, 280, 560, 600)

    f:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    f:SetBackdropColor(0.04, 0.04, 0.06, 0.98)
    f:SetBackdropBorderColor(0.40, 0.50, 0.70, 0.9)

    -- Title bar
    f.titleBar = CreateFrame("Frame", nil, f)
    f.titleBar:SetHeight(28)
    f.titleBar:SetPoint("TOPLEFT", 4, -4)
    f.titleBar:SetPoint("TOPRIGHT", -4, -4)

    f.titleBar.bg = f.titleBar:CreateTexture(nil, "BACKGROUND")
    f.titleBar.bg:SetAllPoints()
    f.titleBar.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(f.titleBar.bg, "VERTICAL", 0.14, 0.20, 0.30, 1, 0.06, 0.08, 0.14, 1)

    f.titleBar.accent = f.titleBar:CreateTexture(nil, "OVERLAY")
    f.titleBar.accent:SetHeight(2)
    f.titleBar.accent:SetPoint("BOTTOMLEFT")
    f.titleBar.accent:SetPoint("BOTTOMRIGHT")
    SetColor(f.titleBar.accent, "accent", "texture")

    -- Icon
    f.titleBar.iconFrame = CreateFrame("Frame", nil, f.titleBar, "BackdropTemplate")
    f.titleBar.iconFrame:SetSize(24, 24)
    f.titleBar.iconFrame:SetPoint("LEFT", 4, 0)
    f.titleBar.iconFrame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    f.titleBar.iconFrame:SetBackdropColor(0, 0, 0, 0.7)
    f.titleBar.iconFrame:SetBackdropBorderColor(0.3, 0.4, 0.6, 0.7)

    f.titleBar.icon = f.titleBar.iconFrame:CreateTexture(nil, "ARTWORK")
    f.titleBar.icon:SetSize(20, 20)
    f.titleBar.icon:SetPoint("CENTER")
    f.titleBar.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    f.titleBar.title = f.titleBar:CreateFontString(nil, "OVERLAY")
    f.titleBar.title:SetPoint("LEFT", f.titleBar.iconFrame, "RIGHT", 6, 0)
    EDM_SF(f.titleBar.title, EDM_F(), 12, "OUTLINE")
    f.titleBar.title:SetShadowOffset(1, -1)

    -- Close button
    local close = CreateFrame("Button", nil, f.titleBar, "BackdropTemplate")
    close:SetSize(20, 20)
    close:SetPoint("RIGHT", -4, 0)
    close:SetBackdrop(CreateSimpleBackdrop())
    SetColor(close, "closeNormal", "backdrop")
    close:SetBackdropBorderColor(0.6, 0.2, 0.2, 0.5)
    close.icon = close:CreateTexture(nil, "OVERLAY")
    close.icon:SetSize(12, 12)
    close.icon:SetPoint("CENTER", 0, 0)
    close.icon:SetTexture("Interface\\AddOns\\EpicDamageMeter\\Textures\\icon_close")
    close.icon:SetVertexColor(1, 0.7, 0.7, 0.8)
    close:SetScript("OnClick", function() f:Hide() end)
    close:SetScript("OnEnter", function(btn)
        SetColor(btn, "closeHover", "backdrop")
        btn.icon:SetVertexColor(1, 0.35, 0.35, 1)
    end)
    close:SetScript("OnLeave", function(btn)
        SetColor(btn, "closeNormal", "backdrop")
        btn.icon:SetVertexColor(1, 0.7, 0.7, 0.8)
    end)

    -- Stats grid
    f.statsFrame = CreateFrame("Frame", nil, f, "BackdropTemplate")
    f.statsFrame:SetHeight(158)
    f.statsFrame:SetPoint("TOPLEFT", f.titleBar, "BOTTOMLEFT", 4, -6)
    f.statsFrame:SetPoint("TOPRIGHT", f.titleBar, "BOTTOMRIGHT", -4, -6)
    f.statsFrame:SetBackdrop(CreateSimpleBackdrop())
    f.statsFrame:SetBackdropColor(0.04, 0.05, 0.07, 0.9)
    f.statsFrame:SetBackdropBorderColor(0.12, 0.15, 0.22, 0.5)

    -- 2-column grid with 6 rows (12 slots). Slots are indexed
    -- (not fixed-name) so ShowSpellDetail can relabel them per damage/healing —
    -- damage shows Normal/Crit averages & ranges, healing shows overheal stats.
    f.statSlots = {}
    for i = 1, 12 do
        local row = math.ceil(i / 2)
        local col = ((i - 1) % 2) + 1

        local label = f.statsFrame:CreateFontString(nil, "OVERLAY")
        EDM_SF(label, EDM_F(), 9, "")
        label:SetPoint("TOPLEFT", 8 + (col - 1) * 160, -6 - (row - 1) * 24)
        label:SetTextColor(0.60, 0.62, 0.68)

        local val = f.statsFrame:CreateFontString(nil, "OVERLAY")
        EDM_SF(val, EDM_F(), 10, "OUTLINE")
        val:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -1)
        val:SetTextColor(1, 1, 1)

        f.statSlots[i] = { label = label, value = val }
    end

    -- Set a stat slot's localized label and value (value defaults to em-dash).
    -- An empty labelKey blanks the whole slot (used to clear unused cells).
    function f:SetStat(index, labelKey, valueText)
        local slot = self.statSlots[index]
        if not slot then return end
        if not labelKey or labelKey == "" then
            slot.label:SetText("")
            slot.value:SetText("")
            return
        end
        slot.label:SetText((L(labelKey) or labelKey) .. ":")
        slot.value:SetText(valueText or "\226\128\148")
    end

    -- Targets section header
    f.targetsLabel = f:CreateFontString(nil, "OVERLAY")
    EDM_SF(f.targetsLabel, EDM_F(), 10, "OUTLINE")
    f.targetsLabel:SetPoint("TOPLEFT", f.statsFrame, "BOTTOMLEFT", 0, -8)
    f.targetsLabel:SetTextColor(0.9, 0.7, 0.3)
    f.targetsLabel:SetText(L("Targets:"))

    -- Targets scrollable content
    f.targetsContent = CreateFrame("Frame", nil, f)
    f.targetsContent:SetPoint("TOPLEFT", f.targetsLabel, "BOTTOMLEFT", 0, -4)
    f.targetsContent:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 20)
    f.targetsContent:SetClipsChildren(true)

    f.targetsScroll = CreateFrame("Frame", nil, f.targetsContent)
    f.targetsScroll:SetPoint("TOPLEFT", 0, 0)
    f.targetsScroll:SetWidth(f.targetsContent:GetWidth() or 300)
    f.targetsScroll:SetHeight(1)

    f.targetBars = {}
    f.targetsScrollOffset = 0

    f.targetsContent:EnableMouseWheel(true)
    f.targetsContent:SetScript("OnMouseWheel", function(_, delta)
        local max = math.max(0, (f.targetsScroll:GetHeight() or 0) - (f.targetsContent:GetHeight() or 100))
        f.targetsScrollOffset = f.targetsScrollOffset - (delta * 22)
        f.targetsScrollOffset = math.max(0, math.min(max, f.targetsScrollOffset))
        f.targetsScroll:SetPoint("TOPLEFT", 0, f.targetsScrollOffset)
    end)

    -- Resize handle (custom grip dots)
    local rh = CreateFrame("Frame", nil, f)
    rh:SetSize(14, 14)
    rh:SetPoint("BOTTOMRIGHT", -1, 1)
    rh:EnableMouse(true)
    rh:SetFrameLevel(f:GetFrameLevel() + 10)
    for ii = 0, 2 do
        local dot = rh:CreateTexture(nil, "OVERLAY")
        dot:SetSize(2, 2)
        dot:SetPoint("BOTTOMRIGHT", -(ii * 4) - 2, (ii * 4) + 2)
        dot:SetColorTexture(0.35, 0.40, 0.50, 0.5)
        if ii == 0 then
            local d2 = rh:CreateTexture(nil, "OVERLAY"); d2:SetSize(2, 2)
            d2:SetPoint("BOTTOMRIGHT", -2, 6); d2:SetColorTexture(0.35, 0.40, 0.50, 0.5)
            local d3 = rh:CreateTexture(nil, "OVERLAY"); d3:SetSize(2, 2)
            d3:SetPoint("BOTTOMRIGHT", -6, 2); d3:SetColorTexture(0.35, 0.40, 0.50, 0.5)
        end
    end
    rh:SetScript("OnMouseDown", function(_, btn)
        if btn == "LeftButton" then f:StartSizing("BOTTOMRIGHT") end
    end)
    rh:SetScript("OnMouseUp", function() f:StopMovingOrSizing() end)

    -- Draggable
    f.titleBar:EnableMouse(true)
    f.titleBar:RegisterForDrag("LeftButton")
    f.titleBar:SetScript("OnDragStart", function() f:StartMoving() end)
    f.titleBar:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)

    -- ESC to close
    tinsert(UISpecialFrames, "EDMSpellDetailFrame")

    f:Hide()
    self.spellDetailFrame = f
end

function DetailWindow:ShowSpellDetail(ability, isDamage, duration)
    if not ability then return end
    if not self.spellDetailFrame then self:CreateSpellDetailFrame() end

    local f = self.spellDetailFrame
    duration = duration or GetDuration()

    -- Title
    local spellInfo = Utils.GetSpellInfo(ability.spellId)
    f.titleBar.icon:SetTexture(spellInfo and spellInfo.icon or ability.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    f.titleBar.title:SetText(ability.name or L("Unknown"))

    -- Stats
    if isDamage then
        local dmg = ability.damage or 0
        local hits = ability.damageHits or 0
        -- Crit% over DIRECT hits only (DoT ticks can't crit).
        local directHits, crits, critPct, ticks = EDM.Database.GetDamageCritStats(ability)
        local avg = hits > 0 and (dmg / hits) or 0
        local dps = dmg / duration

        -- Cast count from the actor's castSpells (for damage-per-cast).
        local castCount = 0
        local curActor = DetailWindow.currentActor
        if curActor and curActor.castSpells and ability.spellId then
            local cs = curActor.castSpells[ability.spellId]
            if cs then castCount = cs.count or 0 end
        end
        local bd = EDM.Database.GetDamageBreakdown(ability, castCount)
        local DASH = "\226\128\148"

        f:SetStat(1, "Total", "|cffff6666" .. Utils.FormatNumber(dmg) .. "|r")
        f:SetStat(2, "Per Second", Utils.FormatNumber(dps) .. " DPS")

        -- Hit counts, crits, averages, ranges and max hit are all combat-log
        -- measurements. Addons have no combat log on 12.0, so the meter API
        -- gives a spell only its total and its rate. Printing "Hits: 0" and
        -- "Max Hit: 0" claims a measured zero; leaving the rows in place with
        -- a dash claims we simply did not see any. Neither is true, so on
        -- those clients the rows are removed and one line says why.
        if not EDM.hasCombatLog then
            -- "Not measurable on this client" was too vague and produced a
            -- support question asking where the biggest single hit had gone.
            -- Naming the missing numbers answers that without being asked.
            -- The reference has the same gap: its maxAmount is the largest
            -- spell TOTAL, used to scale bars, not a biggest hit -- the meter
            -- API simply has no such field.
            f:SetStat(3, "Max Hit / Hits / Crits", L("No combat log for addons in 12.0") or "No combat log for addons in 12.0")
            for i = 4, 12 do f:SetStat(i, "") end
        else
        f:SetStat(3, "Hits", ticks > 0 and string.format("%d (+%d dot)", directHits, ticks) or tostring(directHits))
        f:SetStat(4, "Crits", string.format("%d (%.1f%%)", crits, critPct))
        f:SetStat(5, "Casts", bd.casts > 0 and tostring(bd.casts) or DASH)
        f:SetStat(6, "Per Cast", bd.casts > 0 and Utils.FormatNumber(bd.perCast) or DASH)
        f:SetStat(7, "Normal Avg", bd.normalHits > 0 and Utils.FormatNumber(bd.normalAvg) or DASH)
        f:SetStat(8, "Crit Avg", bd.critHits > 0 and ("|cffffd23a" .. Utils.FormatNumber(bd.critAvg) .. "|r") or DASH)
        f:SetStat(9, "Normal Range", bd.normalHits > 0
            and string.format("%s - %s", Utils.FormatNumber(bd.normalMin), Utils.FormatNumber(bd.normalMax)) or DASH)
        f:SetStat(10, "Crit Range", bd.critHits > 0
            and string.format("|cffffd23a%s - %s|r", Utils.FormatNumber(bd.critMin), Utils.FormatNumber(bd.critMax)) or DASH)
        f:SetStat(11, "Average", Utils.FormatNumber(avg))
        f:SetStat(12, "Max Hit", "|cffff0000" .. Utils.FormatNumber(ability.damageMax or 0) .. "|r")
        end
    else
        local heal = ability.healing or 0
        local hits = ability.healingHits or 0
        local crits = ability.healingCrits or 0
        local critPct = hits > 0 and ((crits / hits) * 100) or 0
        local oh = ability.overhealing or 0
        local totalH = heal + oh
        local ohPct = totalH > 0 and ((oh / totalH) * 100) or 0
        local hps = heal / duration
        local avg = hits > 0 and (heal / hits) or 0
        local DASH = "\226\128\148"

        -- Cast count for heal-per-cast.
        local castCount = 0
        local curActor = DetailWindow.currentActor
        if curActor and curActor.castSpells and ability.spellId then
            local cs = curActor.castSpells[ability.spellId]
            if cs then castCount = cs.count or 0 end
        end
        local perCast = castCount > 0 and (heal / castCount) or 0

        f:SetStat(1, "Total", "|cff66ff66" .. Utils.FormatNumber(heal) .. "|r")
        f:SetStat(2, "Per Second", Utils.FormatNumber(hps) .. " HPS")

        -- Same as the damage side: everything below comes from the combat log.
        if not EDM.hasCombatLog then
            f:SetStat(3, "Max Heal / Hits / Crits", L("No combat log for addons in 12.0") or "No combat log for addons in 12.0")
            for i = 4, 12 do f:SetStat(i, "") end
        else
        f:SetStat(3, "Hits", tostring(hits))
        f:SetStat(4, "Crits", string.format("%d (%.1f%%)", crits, critPct))
        f:SetStat(5, "Casts", castCount > 0 and tostring(castCount) or DASH)
        f:SetStat(6, "Per Cast", castCount > 0 and Utils.FormatNumber(perCast) or DASH)
        f:SetStat(7, "Average", Utils.FormatNumber(avg))
        f:SetStat(8, "Overheal", "|cff888888" .. Utils.FormatNumber(oh) .. "|r")
        f:SetStat(9, "Overheal %", string.format("%.1f%%", ohPct))
        f:SetStat(10, "Effective %", string.format("%.1f%%", 100 - ohPct))
        -- Healing eaten by heal-absorb debuffs (Necrotic Strike etc.)
        local denied = ability.healDenied or 0
        f:SetStat(11, "Denied", denied > 0 and ("|cffcc6688" .. Utils.FormatNumber(denied) .. "|r") or DASH)
        f:SetStat(12, "", DASH)
        end
    end

    -- Targets
    local targets = ability.targets or {}
    local sortedT = {}
    for _, t in pairs(targets) do sortedT[#sortedT + 1] = t end
    table.sort(sortedT, function(a, b)
        local aV = isDamage and (a.damage or 0) or (a.healing or 0)
        local bV = isDamage and (b.damage or 0) or (b.healing or 0)
        return aV > bV
    end)

    local totalAmt = isDamage and math.max(ability.damage or 0, 1) or math.max(ability.healing or 0, 1)
    local maxTVal = 1
    if sortedT[1] then
        maxTVal = math.max(isDamage and (sortedT[1].damage or 0) or (sortedT[1].healing or 0), 1)
    end

    local yOff = 0
    for i, t in ipairs(sortedT) do
        if i > 20 then break end

        local bar = f.targetBars[i]
        if not bar then
            bar = CreateFrame("Frame", nil, f.targetsScroll, "BackdropTemplate")
            bar:SetHeight(20)
            bar.bg = bar:CreateTexture(nil, "BACKGROUND")
            bar.bg:SetAllPoints()
            bar.bg:SetColorTexture(0.05, 0.06, 0.08, 0.9)
            bar.sb = CreateFrame("StatusBar", nil, bar)
            bar.sb:SetAllPoints()
            bar.sb:SetMinMaxValues(0, 1)
            bar.sb:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
            bar.sb:SetAlpha(0.5)
            bar.sb:EnableMouse(false)
            bar.val = bar:CreateFontString(nil, "OVERLAY")
            EDM_SF(bar.val, EDM_F(), 9, "OUTLINE")
            bar.val:SetPoint("RIGHT", -4, 0)
            -- Neither string had a bound here, so a long target name simply
            -- ran through the value. The name now stops at the value's edge
            -- and truncates instead of overlapping.
            bar.name = bar:CreateFontString(nil, "OVERLAY")
            EDM_SF(bar.name, EDM_F(), 9, "OUTLINE")
            bar.name:SetPoint("LEFT", 4, 0)
            bar.name:SetPoint("RIGHT", bar.val, "LEFT", -6, 0)
            bar.name:SetJustifyH("LEFT")
            bar.name:SetWordWrap(false)
            f.targetBars[i] = bar
        end

        local val = isDamage and (t.damage or 0) or (t.healing or 0)
        local pct = (val / totalAmt) * 100

        bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT", f.targetsScroll, "TOPLEFT", 0, -yOff)
        bar:SetPoint("TOPRIGHT", f.targetsScroll, "TOPRIGHT", 0, -yOff)
        bar.name:SetText(t.name or "Unknown")
        bar.val:SetText(string.format("%s (%.1f%%)", Utils.FormatNumber(val), pct))
        bar.sb:SetValue(val / maxTVal)
        bar.sb:SetStatusBarColor(isDamage and 0.8 or 0.2, isDamage and 0.3 or 0.8, isDamage and 0.3 or 0.2, 0.6)
        bar:Show()

        yOff = yOff + 22
    end

    -- Hide unused
    for i = #sortedT + 1, #f.targetBars do
        if f.targetBars[i] then f.targetBars[i]:Hide() end
    end

    f.targetsScroll:SetHeight(math.max(yOff, 1))
    f.targetsScrollOffset = 0
    f.targetsScroll:SetPoint("TOPLEFT", 0, 0)

    f:Show()
end
