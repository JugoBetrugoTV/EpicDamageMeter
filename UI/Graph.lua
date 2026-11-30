--[[
    EpicDamageMeter - Graph
    DPS/HPS timeline graph. Catmull-Rom curves, area fills, crosshair, peak markers.
]]

local ADDON_NAME, EDM = ...

EDM.Graph = {}
local Graph = EDM.Graph
local Utils = EDM.Utils
local C = EDM.Constants

local function L(key)
    local t = _G.EpicDamageMeter_Locale
    if t and t[key] then return t[key] end
    return key
end

-- State
Graph.frame = nil
Graph.canvas = nil
Graph.dataPoints = {}
Graph.maxPoints = 600
Graph.updateInterval = 0.5
Graph.lastUpdate = 0
Graph.peakDPS = 0
Graph.peakHPS = 0

-- Crosshair perf
Graph._cachedMaxValue = 0
Graph._cachedDuration = 0
Graph._cachedStartTime = 0
Graph._crosshairElapsed = 0
Graph._crosshairThrottle = 0.033

-- Pulse animation
Graph._pulseElapsed = 0
Graph._pulseDir = 1

-- Color palette. Coral and mint on dark glass; the grid is a few faint
-- horizontal hairlines rather than a boxed chart.
local DPS_COLOR   = { 1.00, 0.42, 0.36 }   -- coral
local DPS_GLOW    = { 1.00, 0.55, 0.45 }   -- warm glow
local HPS_COLOR   = { 0.30, 0.90, 0.62 }   -- mint
local HPS_GLOW    = { 0.45, 1.00, 0.72 }   -- light glow
local GRID_MAJOR  = { 1.00, 1.00, 1.00, 0.08 }
local GRID_MINOR  = { 1.00, 1.00, 1.00, 0.045 }
local DISC        = "Interface\\AddOns\\EpicDamageMeter\\Textures\\nova_disc"
local CANVAS_BG1  = { 0.008, 0.010, 0.020 }  -- canvas gradient top
local CANVAS_BG2  = { 0.020, 0.025, 0.045 }  -- canvas gradient bottom
local FRAME_BG    = { 0.014, 0.016, 0.028 }
local ACCENT      = { 0.40, 0.58, 1.0 }
local ACCENT_DIM  = { 0.25, 0.38, 0.70 }
local TITLE_BG1   = { 0.055, 0.060, 0.090 }  -- title gradient top
local TITLE_BG2   = { 0.028, 0.032, 0.050 }  -- title gradient bottom
local BOTTOM_BG   = { 0.022, 0.025, 0.042 }
local TEXT_DIM    = { 0.42, 0.46, 0.58 }
local TEXT_MED    = { 0.58, 0.62, 0.76 }
local TEXT_BRIGHT = { 0.82, 0.85, 0.92 }
local WHITE8 = "Interface\\Buttons\\WHITE8X8"
local TPATH  = "Interface\\AddOns\\EpicDamageMeter\\Textures\\"

-- Math
local mmax  = math.max
local mmin  = math.min
local mabs  = math.abs
local mfloor = math.floor
local mceil  = math.ceil

local function FormatValue(v)
    -- Wash through tonumber to strip SecretValue taint (PvP arenas)
    v = tonumber(tostring(v or 0)) or 0
    if Utils and Utils.FormatNumber then return Utils.FormatNumber(v) end
    if v >= 1e6 then return ("%.1fM"):format(v/1e6)
    elseif v >= 1e3 then return ("%.1fK"):format(v/1e3)
    else return ("%.0f"):format(v) end
end

local function FormatTime(sec)
    -- Wash through tonumber to strip SecretValue taint (PvP arenas)
    sec = tonumber(tostring(sec or 0)) or 0
    if sec >= 60 then return ("%d:%02d"):format(mfloor(sec/60), mfloor(sec%60))
    else return (":%02d"):format(mfloor(sec)) end
end

-- Catmull-Rom spline
local function CatmullRom(p0, p1, p2, p3, t)
    local t2, t3 = t*t, t*t*t
    return 0.5*((2*p1)+(-p0+p2)*t+(2*p0-5*p1+4*p2-p3)*t2+(-p0+3*p1-3*p2+p3)*t3)
end

local function SmoothPoints(raw, segs)
    local n = #raw
    if n < 3 then return raw end
    segs = segs or 4
    local out, k = {}, 0
    for i = 1, n-1 do
        local p0 = raw[mmax(1, i-1)]
        local p1 = raw[i]
        local p2 = raw[mmin(n, i+1)]
        local p3 = raw[mmin(n, i+2)]
        for s = 0, segs-1 do
            local t = s/segs
            k = k+1
            out[k] = {
                x = CatmullRom(p0.x, p1.x, p2.x, p3.x, t),
                y = mmax(0, CatmullRom(p0.y, p1.y, p2.y, p3.y, t))
            }
        end
    end
    k = k+1
    out[k] = { x = raw[n].x, y = raw[n].y }
    return out
end

-- ═══════════════════════════════════════════════════════════════════════════
-- INITIALIZE
-- ═══════════════════════════════════════════════════════════════════════════
function Graph:Initialize(parent)
    if self.frame then return self.frame end
    local gdb = EDM.db and EDM.db.profile.graph or {}

    -- ── Main Frame ──
    local f = CreateFrame("Frame", "EDMGraphFrame", parent or UIParent, "BackdropTemplate")
    f:SetSize(gdb.width or 440, gdb.height or 230)
    f:SetPoint("TOPLEFT", parent or UIParent, "TOPRIGHT", 5, 0)
    f:SetFrameStrata("MEDIUM")
    f:SetFrameLevel(10)
    f:SetMovable(true)
    f:SetResizable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    if f.SetResizeBounds then f:SetResizeBounds(300, 160, 900, 550) end

    f:SetBackdrop({
        bgFile = WHITE8, edgeFile = WHITE8, edgeSize = 1,
        insets = { left=1, right=1, top=1, bottom=1 }
    })
    f:SetBackdropColor(FRAME_BG[1], FRAME_BG[2], FRAME_BG[3], 0.98)
    f:SetBackdropBorderColor(0.08, 0.10, 0.18, 0.70)
    self.frame = f

    -- Outer glow shadow (simulated with 4 edge textures)
    local glowA = 0.08
    local gs = 3
    local gTop = f:CreateTexture(nil,"BACKGROUND",nil,-8)
    gTop:SetHeight(gs); gTop:SetPoint("BOTTOMLEFT",f,"TOPLEFT",-gs,0); gTop:SetPoint("BOTTOMRIGHT",f,"TOPRIGHT",gs,0)
    gTop:SetTexture(WHITE8); EDM_SG(gTop, "VERTICAL", 0,0,0,0, 0,0,0,glowA)
    local gBot = f:CreateTexture(nil,"BACKGROUND",nil,-8)
    gBot:SetHeight(gs); gBot:SetPoint("TOPLEFT",f,"BOTTOMLEFT",-gs,0); gBot:SetPoint("TOPRIGHT",f,"BOTTOMRIGHT",gs,0)
    gBot:SetTexture(WHITE8); EDM_SG(gBot, "VERTICAL", 0,0,0,glowA, 0,0,0,0)
    local gLef = f:CreateTexture(nil,"BACKGROUND",nil,-8)
    gLef:SetWidth(gs); gLef:SetPoint("TOPRIGHT",f,"TOPLEFT",0,gs); gLef:SetPoint("BOTTOMRIGHT",f,"BOTTOMLEFT",0,-gs)
    gLef:SetTexture(WHITE8); EDM_SG(gLef, "HORIZONTAL", 0,0,0,0, 0,0,0,glowA)
    local gRig = f:CreateTexture(nil,"BACKGROUND",nil,-8)
    gRig:SetWidth(gs); gRig:SetPoint("TOPLEFT",f,"TOPRIGHT",0,gs); gRig:SetPoint("BOTTOMLEFT",f,"BOTTOMRIGHT",0,-gs)
    gRig:SetTexture(WHITE8); EDM_SG(gRig, "HORIZONTAL", 0,0,0,glowA, 0,0,0,0)

    -- ── Title Bar (30px) ──
    local tb = CreateFrame("Frame", nil, f)
    tb:SetHeight(30); tb:SetPoint("TOPLEFT"); tb:SetPoint("TOPRIGHT")
    self.titleBar = tb

    local tbBg = tb:CreateTexture(nil, "BACKGROUND")
    tbBg:SetAllPoints(); tbBg:SetTexture(WHITE8)
    EDM_SG(tbBg, "VERTICAL", TITLE_BG2[1], TITLE_BG2[2], TITLE_BG2[3], 1, TITLE_BG1[1], TITLE_BG1[2], TITLE_BG1[3], 1)

    -- Accent gradient bar at very top (DPS red → HPS green)
    local accent = tb:CreateTexture(nil, "OVERLAY", nil, 2)
    accent:SetHeight(2); accent:SetPoint("TOPLEFT"); accent:SetPoint("TOPRIGHT")
    accent:SetTexture(WHITE8)
    EDM_SG(accent, "HORIZONTAL", DPS_COLOR[1], DPS_COLOR[2], DPS_COLOR[3], 0.80, HPS_COLOR[1], HPS_COLOR[2], HPS_COLOR[3], 0.80)

    -- Subtle inner highlight at top of title
    local tbHL = tb:CreateTexture(nil, "ARTWORK", nil, 1)
    tbHL:SetHeight(1); tbHL:SetPoint("TOPLEFT",0,-2); tbHL:SetPoint("TOPRIGHT",0,-2)
    tbHL:SetTexture(WHITE8)
    EDM_SG(tbHL, "HORIZONTAL", 1,1,1,0, 1,1,1,0.03)

    -- Bottom separator with glow
    local sep = tb:CreateTexture(nil, "ARTWORK")
    sep:SetHeight(1); sep:SetPoint("BOTTOMLEFT"); sep:SetPoint("BOTTOMRIGHT")
    sep:SetColorTexture(0.18, 0.20, 0.30, 0.50)
    local sepGlow = tb:CreateTexture(nil, "ARTWORK", nil, -1)
    sepGlow:SetHeight(4); sepGlow:SetPoint("TOPLEFT", sep, "BOTTOMLEFT"); sepGlow:SetPoint("TOPRIGHT", sep, "BOTTOMRIGHT")
    sepGlow:SetTexture(WHITE8)
    EDM_SG(sepGlow, "VERTICAL", 0,0,0,0, ACCENT[1]*0.15, ACCENT[2]*0.15, ACCENT[3]*0.15, 0.15)

    -- Title
    local title = tb:CreateFontString(nil, "OVERLAY")
    EDM_SF(title, EDM_F(), 11, "")
    title:SetPoint("LEFT", 12, 0)
    title:SetShadowOffset(1,-1); title:SetShadowColor(0,0,0,0.9)
    title:SetText(
        ("|cff%02x%02x%02xDPS|r |cff%02x%02x%02x/|r |cff%02x%02x%02xHPS|r |cff%02x%02x%02xGraph|r"):format(
        DPS_COLOR[1]*255, DPS_COLOR[2]*255, DPS_COLOR[3]*255,
        TEXT_DIM[1]*255, TEXT_DIM[2]*255, TEXT_DIM[3]*255,
        HPS_COLOR[1]*255, HPS_COLOR[2]*255, HPS_COLOR[3]*255,
        TEXT_MED[1]*255, TEXT_MED[2]*255, TEXT_MED[3]*255))

    -- Close button: the addon's close icon, in a round hover glow
    local cb = CreateFrame("Button", nil, tb)
    cb:SetSize(24,24); cb:SetPoint("RIGHT", -3, 0)
    cb.bg = cb:CreateTexture(nil,"BACKGROUND"); cb.bg:SetAllPoints()
    cb.bg:SetColorTexture(0,0,0,0)
    cb.icon = cb:CreateTexture(nil,"OVERLAY"); cb.icon:SetSize(11,11); cb.icon:SetPoint("CENTER")
    cb.icon:SetTexture(TPATH .. "icon_close")
    cb.icon:SetVertexColor(TEXT_MED[1], TEXT_MED[2], TEXT_MED[3], 0.8)
    -- The two rotated strokes it used before stay as hidden objects: the
    -- hover handlers below still colour them.
    cb.x1 = cb:CreateTexture(nil,"OVERLAY"); cb.x1:SetSize(10,1.5); cb.x1:SetPoint("CENTER")
    cb.x1:SetColorTexture(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 0.6)
    cb.x1:SetRotation(math.rad(45)); cb.x1:Hide()
    cb.x2 = cb:CreateTexture(nil,"OVERLAY"); cb.x2:SetSize(10,1.5); cb.x2:SetPoint("CENTER")
    cb.x2:SetColorTexture(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 0.6)
    cb.x2:SetRotation(math.rad(-45)); cb.x2:Hide()
    cb:SetScript("OnClick", function()
        f:Hide()
        if EDM.db and EDM.db.profile.graph then EDM.db.profile.graph.enabled = false end
    end)
    cb:SetScript("OnEnter", function(b)
        b.x1:SetColorTexture(1,0.35,0.35,1); b.x2:SetColorTexture(1,0.35,0.35,1)
        b.icon:SetVertexColor(1, 0.40, 0.40, 1)
        b.bg:SetTexture(DISC); b.bg:SetVertexColor(1, 0.25, 0.25, 0.14)
    end)
    cb:SetScript("OnLeave", function(b)
        b.x1:SetColorTexture(TEXT_DIM[1],TEXT_DIM[2],TEXT_DIM[3],0.6)
        b.x2:SetColorTexture(TEXT_DIM[1],TEXT_DIM[2],TEXT_DIM[3],0.6)
        b.icon:SetVertexColor(TEXT_MED[1], TEXT_MED[2], TEXT_MED[3], 0.8)
        b.bg:SetColorTexture(0,0,0,0)
    end)

    -- Drag from title
    tb:EnableMouse(true); tb:RegisterForDrag("LeftButton")
    tb:SetScript("OnDragStart", function() f:StartMoving() end)
    tb:SetScript("OnDragStop",  function() f:StopMovingOrSizing() end)

    -- ── Canvas ──
    local cv = CreateFrame("Frame", nil, f, "BackdropTemplate")
    cv:SetPoint("TOPLEFT", f, "TOPLEFT", 48, -36)
    cv:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 34)
    cv:SetBackdrop({
        bgFile = WHITE8, edgeFile = WHITE8, edgeSize = 1,
        insets = {left=1,right=1,top=1,bottom=1}
    })
    -- Open chart: no inner box or frame, the curves sit straight on the
    -- window's glass. The backdrop object stays (other code may colour it).
    cv:SetBackdropColor(0, 0, 0, 0)
    cv:SetBackdropBorderColor(0, 0, 0, 0)
    self.canvas = cv

    -- Canvas gradient overlay (top = slightly lighter for depth)
    local cvGrad = cv:CreateTexture(nil,"BACKGROUND",nil,2)
    cvGrad:SetAllPoints()
    cvGrad:SetTexture(WHITE8)
    EDM_SG(cvGrad, "VERTICAL", CANVAS_BG2[1], CANVAS_BG2[2], CANVAS_BG2[3], 0.6, CANVAS_BG1[1], CANVAS_BG1[2], CANVAS_BG1[3], 0.0)
    cvGrad:Hide()

    -- v2.4.19: split accent stripes on the Y-axis edge so the chart reads
    -- as a "billboard". Red half top (DPS colour), green half bottom (HPS).
    local axisR = cv:CreateTexture(nil, "OVERLAY", nil, 1)
    axisR:SetWidth(2)
    axisR:SetPoint("TOPLEFT", -2, 0)
    axisR:SetPoint("BOTTOM", cv, "LEFT", -2, 0)
    axisR:SetTexture(WHITE8)
    EDM_SG(axisR, "VERTICAL",
        DPS_COLOR[1], DPS_COLOR[2], DPS_COLOR[3], 0.85,
        DPS_COLOR[1] * 0.4, DPS_COLOR[2] * 0.4, DPS_COLOR[3] * 0.4, 0.45)

    local axisG = cv:CreateTexture(nil, "OVERLAY", nil, 1)
    axisG:SetWidth(2)
    axisG:SetPoint("TOP", cv, "LEFT", -2, 0)
    axisG:SetPoint("BOTTOMLEFT", -2, 0)
    axisG:SetTexture(WHITE8)
    EDM_SG(axisG, "VERTICAL",
        HPS_COLOR[1] * 0.4, HPS_COLOR[2] * 0.4, HPS_COLOR[3] * 0.4, 0.45,
        HPS_COLOR[1], HPS_COLOR[2], HPS_COLOR[3], 0.85)
    -- The two-colour "billboard" edge read as decoration, not data.
    axisR:Hide(); axisG:Hide()

    -- X-axis (bottom) accent: dim white fade — separates chart from labels
    local axisX = cv:CreateTexture(nil, "OVERLAY", nil, 1)
    axisX:SetHeight(1)
    axisX:SetPoint("BOTTOMLEFT", 0, -1)
    axisX:SetPoint("BOTTOMRIGHT", 0, -1)
    axisX:SetTexture(WHITE8)
    EDM_SG(axisX, "HORIZONTAL", 1, 1, 1, 0.14, 1, 1, 1, 0.14)

    -- Subtle vignette (top and bottom edge darkening)
    local vt = cv:CreateTexture(nil,"BACKGROUND",nil,3)
    vt:SetHeight(30); vt:SetPoint("TOPLEFT",1,-1); vt:SetPoint("TOPRIGHT",-1,-1)
    vt:SetTexture(WHITE8)
    EDM_SG(vt, "VERTICAL", 0,0,0,0, 0,0,0,0.10)
    local vb = cv:CreateTexture(nil,"BACKGROUND",nil,3)
    vb:SetHeight(20); vb:SetPoint("BOTTOMLEFT",1,1); vb:SetPoint("BOTTOMRIGHT",-1,1)
    vb:SetTexture(WHITE8)
    EDM_SG(vb, "VERTICAL", 0,0,0,0.08, 0,0,0,0)
    vt:Hide(); vb:Hide()

    -- ── Bottom Info Bar ──
    local bib = CreateFrame("Frame", nil, f)
    bib:SetHeight(28); bib:SetPoint("BOTTOMLEFT"); bib:SetPoint("BOTTOMRIGHT")
    local bibBg = bib:CreateTexture(nil, "BACKGROUND")
    bibBg:SetAllPoints(); bibBg:SetTexture(WHITE8)
    EDM_SG(bibBg, "VERTICAL", BOTTOM_BG[1]*0.8, BOTTOM_BG[2]*0.8, BOTTOM_BG[3]*0.8, 0.95, BOTTOM_BG[1], BOTTOM_BG[2], BOTTOM_BG[3], 0.95)
    bibBg:Hide()   -- the footer is text on the glass, not a strip
    local bibSep = bib:CreateTexture(nil,"ARTWORK")
    bibSep:SetHeight(1); bibSep:SetPoint("TOPLEFT", 10, 0); bibSep:SetPoint("TOPRIGHT", -10, 0)
    bibSep:SetColorTexture(1, 1, 1, 0.06)
    self.bottomBar = bib

    -- ── Build sub-elements ──
    self:CreateGrid()
    self:CreateAxisLabels()
    self:CreateLegend()
    self:CreateCrosshair()
    self:CreateResizeHandle()
    self:CreatePulseDot()

    -- Pools
    self.linePool = {}; self.linePoolIdx = 0
    self.fillPool = {}; self.fillPoolIdx = 0

    -- No-data placeholder
    self.noDataLabel = cv:CreateFontString(nil, "OVERLAY")
    EDM_SF(self.noDataLabel, EDM_F(), 11, "")
    self.noDataLabel:SetPoint("CENTER", 0, 8)
    self.noDataLabel:SetTextColor(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 0.40)
    self.noDataLabel:SetShadowOffset(1,-1); self.noDataLabel:SetShadowColor(0,0,0,0.5)
    self.noDataLabel:SetText(L("No data \226\128\148 enter combat to start tracking"))

    -- Subtle subtext
    self.noDataSub = cv:CreateFontString(nil, "OVERLAY")
    EDM_SF(self.noDataSub, EDM_F(), 8, "")
    self.noDataSub:SetPoint("TOP", self.noDataLabel, "BOTTOM", 0, -4)
    self.noDataSub:SetTextColor(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 0.25)
    self.noDataSub:SetText(L("Graph records automatically during combat"))

    f:Hide()
    return f
end

-- ═══════════════════════════════════════════════════════════════════════════
-- GRID (5 horizontal major + 4 minor, 8 vertical)
-- ═══════════════════════════════════════════════════════════════════════════
function Graph:CreateGrid()
    self.gridH = {}
    -- 5 major horizontal lines (0%, 25%, 50%, 75%, 100%)
    for i = 0, 4 do
        local t = self.canvas:CreateTexture(nil,"BACKGROUND",nil,1)
        t:SetHeight(1)
        local c = (i == 0 or i == 4) and GRID_MAJOR or GRID_MINOR
        t:SetColorTexture(c[1], c[2], c[3], c[4])
        self.gridH[i] = t
    end
    -- 4 minor horizontal lines between majors (12.5%, 37.5%, 62.5%, 87.5%)
    self.gridHm = {}
    for i = 1, 4 do
        local t = self.canvas:CreateTexture(nil,"BACKGROUND",nil,1)
        t:SetHeight(1)
        t:SetColorTexture(GRID_MINOR[1], GRID_MINOR[2], GRID_MINOR[3], GRID_MINOR[4]*0.4)
        t:Hide()   -- five quiet levels are enough to read a value off
        self.gridHm[i] = t
    end
    self.gridV = {}
    for i = 0, 7 do
        local t = self.canvas:CreateTexture(nil,"BACKGROUND",nil,1)
        t:SetWidth(1)
        local a = (i == 0 or i == 7) and GRID_MAJOR[4] or GRID_MINOR[4]
        t:SetColorTexture(GRID_MINOR[1], GRID_MINOR[2], GRID_MINOR[3], a)
        t:Hide()   -- time reads from the axis labels; columns only add noise
        self.gridV[i] = t
    end
end

function Graph:LayoutGrid()
    local w, h = self.canvas:GetWidth(), self.canvas:GetHeight()
    if not w or not h or w < 1 or h < 1 then return end
    for i = 0, 4 do
        local t = self.gridH[i]; t:ClearAllPoints()
        t:SetPoint("LEFT", self.canvas, "BOTTOMLEFT", 0, (i/4)*h)
        t:SetPoint("RIGHT", self.canvas, "BOTTOMRIGHT", 0, (i/4)*h)
    end
    for i = 1, 4 do
        local t = self.gridHm[i]; t:ClearAllPoints()
        local frac = (i - 0.5) / 4
        t:SetPoint("LEFT", self.canvas, "BOTTOMLEFT", 0, frac*h)
        t:SetPoint("RIGHT", self.canvas, "BOTTOMRIGHT", 0, frac*h)
    end
    for i = 0, 7 do
        local t = self.gridV[i]; t:ClearAllPoints()
        t:SetPoint("TOP", self.canvas, "TOPLEFT", (i/7)*w, 0)
        t:SetPoint("BOTTOM", self.canvas, "BOTTOMLEFT", (i/7)*w, 0)
    end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- AXIS LABELS
-- ═══════════════════════════════════════════════════════════════════════════
function Graph:CreateAxisLabels()
    self.yLabels = {}
    for i = 0, 4 do
        local l = self.frame:CreateFontString(nil,"OVERLAY")
        EDM_SF(l, EDM_F(), 7.5, "")
        l:SetTextColor(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 0.65)
        l:SetJustifyH("RIGHT"); l:SetWidth(40)
        l:SetShadowOffset(1,-1); l:SetShadowColor(0,0,0,0.6)
        self.yLabels[i] = l
    end
    self.xLabels = {}
    for i = 0, 5 do
        local l = self.frame:CreateFontString(nil,"OVERLAY")
        EDM_SF(l, EDM_F(), 7.5, "")
        l:SetTextColor(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 0.65)
        l:SetJustifyH("CENTER")
        l:SetShadowOffset(1,-1); l:SetShadowColor(0,0,0,0.6)
        self.xLabels[i] = l
    end
end

function Graph:LayoutAxisLabels(maxVal, dur)
    local w = self.canvas:GetWidth() or 300
    local h = self.canvas:GetHeight() or 150
    for i = 0, 4 do
        local l = self.yLabels[i]
        l:ClearAllPoints()
        l:SetPoint("BOTTOMRIGHT", self.canvas, "BOTTOMLEFT", -4, (i/4)*h - 5)
        l:SetText(FormatValue((i/4)*maxVal))
    end
    for i = 0, 5 do
        local l = self.xLabels[i]
        l:ClearAllPoints()
        l:SetPoint("TOP", self.canvas, "BOTTOMLEFT", (i/5)*w, -4)
        l:SetText(FormatTime((i/5)*dur))
    end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- LEGEND (in title bar) + BOTTOM INFO BAR
-- ═══════════════════════════════════════════════════════════════════════════
function Graph:CreateLegend()
    local lg = CreateFrame("Frame", nil, self.frame)
    lg:SetSize(300, 20); lg:SetPoint("TOPRIGHT", self.titleBar, "TOPRIGHT", -34, -5)
    self.legend = lg

    -- DPS legend item
    local dBox = lg:CreateTexture(nil,"ARTWORK")
    dBox:SetSize(8,8); dBox:SetPoint("LEFT")
    dBox:SetTexture(DISC); dBox:SetVertexColor(DPS_COLOR[1], DPS_COLOR[2], DPS_COLOR[3], 1)
    -- Soft halo behind the dot
    local dBoxGlow = lg:CreateTexture(nil,"ARTWORK",nil,-1)
    dBoxGlow:SetSize(16,16); dBoxGlow:SetPoint("CENTER", dBox)
    dBoxGlow:SetTexture(DISC); dBoxGlow:SetVertexColor(DPS_COLOR[1], DPS_COLOR[2], DPS_COLOR[3], 0.18)

    local dLbl = lg:CreateFontString(nil,"OVERLAY")
    EDM_SF(dLbl, EDM_F(), 9, "")
    dLbl:SetPoint("LEFT", dBox, "RIGHT", 5, 0)
    dLbl:SetText("DPS"); dLbl:SetTextColor(TEXT_BRIGHT[1], TEXT_BRIGHT[2], TEXT_BRIGHT[3], 0.75)

    self.legend.dpsValue = lg:CreateFontString(nil,"OVERLAY")
    EDM_SF(self.legend.dpsValue, EDM_F(), 9, "")
    self.legend.dpsValue:SetPoint("LEFT", dLbl, "RIGHT", 5, 0)
    self.legend.dpsValue:SetTextColor(DPS_COLOR[1], DPS_COLOR[2], DPS_COLOR[3], 1)
    self.legend.dpsValue:SetText("0")

    -- HPS legend item
    local hBox = lg:CreateTexture(nil,"ARTWORK")
    hBox:SetSize(8,8); hBox:SetPoint("LEFT", self.legend.dpsValue, "RIGHT", 18, 0)
    hBox:SetTexture(DISC); hBox:SetVertexColor(HPS_COLOR[1], HPS_COLOR[2], HPS_COLOR[3], 1)
    local hBoxGlow = lg:CreateTexture(nil,"ARTWORK",nil,-1)
    hBoxGlow:SetSize(16,16); hBoxGlow:SetPoint("CENTER", hBox)
    hBoxGlow:SetTexture(DISC); hBoxGlow:SetVertexColor(HPS_COLOR[1], HPS_COLOR[2], HPS_COLOR[3], 0.18)

    local hLbl = lg:CreateFontString(nil,"OVERLAY")
    EDM_SF(hLbl, EDM_F(), 9, "")
    hLbl:SetPoint("LEFT", hBox, "RIGHT", 5, 0)
    hLbl:SetText("HPS"); hLbl:SetTextColor(TEXT_BRIGHT[1], TEXT_BRIGHT[2], TEXT_BRIGHT[3], 0.75)

    self.legend.hpsValue = lg:CreateFontString(nil,"OVERLAY")
    EDM_SF(self.legend.hpsValue, EDM_F(), 9, "")
    self.legend.hpsValue:SetPoint("LEFT", hLbl, "RIGHT", 5, 0)
    self.legend.hpsValue:SetTextColor(HPS_COLOR[1], HPS_COLOR[2], HPS_COLOR[3], 1)
    self.legend.hpsValue:SetText("0")

    -- Bottom bar: Peak info (left) + Duration (right)
    self.peakLabel = self.bottomBar:CreateFontString(nil,"OVERLAY")
    EDM_SF(self.peakLabel, EDM_F(), 8, "")
    self.peakLabel:SetPoint("LEFT", self.bottomBar, "LEFT", 52, 0)
    self.peakLabel:SetTextColor(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 0.80)
    self.peakLabel:SetShadowOffset(1,-1); self.peakLabel:SetShadowColor(0,0,0,0.6)
    self:UpdatePeakText()

    self.durationLabel = self.bottomBar:CreateFontString(nil,"OVERLAY")
    EDM_SF(self.durationLabel, EDM_F(), 8, "")
    self.durationLabel:SetPoint("RIGHT", self.bottomBar, "RIGHT", -12, 0)
    self.durationLabel:SetTextColor(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 0.80)
    self.durationLabel:SetShadowOffset(1,-1); self.durationLabel:SetShadowColor(0,0,0,0.6)
    self.durationLabel:SetText("")
end

function Graph:UpdatePeakText()
    if not self.peakLabel then return end
    self.peakLabel:SetText(
        ("|cff%02x%02x%02xPeak:|r %s   |cff%02x%02x%02x\226\128\162|r   |cff%02x%02x%02xPeak:|r %s"):format(
        DPS_COLOR[1]*255, DPS_COLOR[2]*255, DPS_COLOR[3]*255, FormatValue(self.peakDPS),
        TEXT_DIM[1]*255, TEXT_DIM[2]*255, TEXT_DIM[3]*255,
        HPS_COLOR[1]*255, HPS_COLOR[2]*255, HPS_COLOR[3]*255, FormatValue(self.peakHPS)))
end

function Graph:UpdateLegendValues(dps, hps)
    if self.legend then
        if self.legend.dpsValue then self.legend.dpsValue:SetText(FormatValue(dps)) end
        if self.legend.hpsValue then self.legend.hpsValue:SetText(FormatValue(hps)) end
    end
    if dps > self.peakDPS then self.peakDPS = dps end
    if hps > self.peakHPS then self.peakHPS = hps end
    self:UpdatePeakText()
end

-- ═══════════════════════════════════════════════════════════════════════════
-- LIVE PULSE DOT (animated dot at end of line)
-- ═══════════════════════════════════════════════════════════════════════════
function Graph:CreatePulseDot()
    -- DPS pulse: round glow + round dot (they were squares)
    self.pulseDPS = self.canvas:CreateTexture(nil,"OVERLAY",nil,6)
    self.pulseDPS:SetSize(8,8)
    self.pulseDPS:SetTexture(DISC); self.pulseDPS:SetVertexColor(DPS_COLOR[1], DPS_COLOR[2], DPS_COLOR[3], 1)
    self.pulseDPS:Hide()
    self.pulseDPSGlow = self.canvas:CreateTexture(nil,"OVERLAY",nil,5)
    self.pulseDPSGlow:SetSize(14,14)
    self.pulseDPSGlow:SetTexture(DISC); self.pulseDPSGlow:SetVertexColor(DPS_COLOR[1], DPS_COLOR[2], DPS_COLOR[3], 0.35)
    self.pulseDPSGlow:Hide()

    -- HPS pulse
    self.pulseHPS = self.canvas:CreateTexture(nil,"OVERLAY",nil,6)
    self.pulseHPS:SetSize(8,8)
    self.pulseHPS:SetTexture(DISC); self.pulseHPS:SetVertexColor(HPS_COLOR[1], HPS_COLOR[2], HPS_COLOR[3], 1)
    self.pulseHPS:Hide()
    self.pulseHPSGlow = self.canvas:CreateTexture(nil,"OVERLAY",nil,5)
    self.pulseHPSGlow:SetSize(14,14)
    self.pulseHPSGlow:SetTexture(DISC); self.pulseHPSGlow:SetVertexColor(HPS_COLOR[1], HPS_COLOR[2], HPS_COLOR[3], 0.35)
    self.pulseHPSGlow:Hide()

    -- Animate with OnUpdate
    self.frame:HookScript("OnUpdate", function(_, dt)
        if not self.pulseDPS:IsShown() then return end
        self._pulseElapsed = self._pulseElapsed + dt * 2.5
        local a = 0.55 + 0.45 * math.sin(self._pulseElapsed)
        self.pulseDPSGlow:SetAlpha(a * 0.25)
        self.pulseHPSGlow:SetAlpha(a * 0.25)
        local sz = 10 + 4 * a
        self.pulseDPSGlow:SetSize(sz, sz)
        self.pulseHPSGlow:SetSize(sz, sz)
    end)
end

-- ═══════════════════════════════════════════════════════════════════════════
-- CROSSHAIR
-- ═══════════════════════════════════════════════════════════════════════════
function Graph:CreateCrosshair()
    local cv = self.canvas

    -- Vertical line (accent-colored, dashed effect via gradient)
    self.chV = cv:CreateTexture(nil,"OVERLAY",nil,3)
    self.chV:SetWidth(1)
    self.chV:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.30)
    self.chV:Hide()

    -- Horizontal line (subtle)
    self.chH = cv:CreateTexture(nil,"OVERLAY",nil,3)
    self.chH:SetHeight(1)
    -- Kept but clear: the vertical guide and the dots say where you are.
    self.chH:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0)
    self.chH:Hide()

    -- Tooltip frame
    local tt = CreateFrame("Frame", nil, cv, "BackdropTemplate")
    tt:SetSize(155, 72); tt:SetFrameStrata("TOOLTIP")
    tt:SetBackdrop({
        bgFile = WHITE8, edgeFile = WHITE8, edgeSize = 1,
        insets = {left=1,right=1,top=1,bottom=1}
    })
    tt:SetBackdropColor(0.018, 0.020, 0.035, 0.97)
    tt:SetBackdropBorderColor(ACCENT_DIM[1], ACCENT_DIM[2], ACCENT_DIM[3], 0.35)
    tt:Hide()
    self.chTT = tt

    -- Tooltip accent line (top)
    local ta = tt:CreateTexture(nil,"OVERLAY",nil,2)
    ta:SetHeight(2); ta:SetPoint("TOPLEFT",1,-1); ta:SetPoint("TOPRIGHT",-1,-1)
    ta:SetTexture(WHITE8)
    EDM_SG(ta, "HORIZONTAL", DPS_COLOR[1]*0.5, DPS_COLOR[2]*0.5, DPS_COLOR[3]*0.5, 0.4, HPS_COLOR[1]*0.5, HPS_COLOR[2]*0.5, HPS_COLOR[3]*0.5, 0.4)

    tt.timeText = tt:CreateFontString(nil,"OVERLAY")
    EDM_SF(tt.timeText, EDM_F(), 8, "")
    tt.timeText:SetPoint("TOPLEFT", 10, -8)
    tt.timeText:SetTextColor(TEXT_MED[1], TEXT_MED[2], TEXT_MED[3], 1)

    tt.dpsIcon = tt:CreateTexture(nil,"OVERLAY")
    tt.dpsIcon:SetSize(6,6); tt.dpsIcon:SetPoint("TOPLEFT", 10, -23)
    tt.dpsIcon:SetTexture(DISC); tt.dpsIcon:SetVertexColor(DPS_COLOR[1], DPS_COLOR[2], DPS_COLOR[3], 1)

    tt.dpsText = tt:CreateFontString(nil,"OVERLAY")
    EDM_SF(tt.dpsText, EDM_F(), 9, "")
    tt.dpsText:SetPoint("LEFT", tt.dpsIcon, "RIGHT", 6, 0)
    tt.dpsText:SetTextColor(DPS_COLOR[1]*0.95, DPS_COLOR[2]*0.95, DPS_COLOR[3]*0.95, 1)

    tt.hpsIcon = tt:CreateTexture(nil,"OVERLAY")
    tt.hpsIcon:SetSize(6,6); tt.hpsIcon:SetPoint("TOPLEFT", 10, -39)
    tt.hpsIcon:SetTexture(DISC); tt.hpsIcon:SetVertexColor(HPS_COLOR[1], HPS_COLOR[2], HPS_COLOR[3], 1)

    tt.hpsText = tt:CreateFontString(nil,"OVERLAY")
    EDM_SF(tt.hpsText, EDM_F(), 9, "")
    tt.hpsText:SetPoint("LEFT", tt.hpsIcon, "RIGHT", 6, 0)
    tt.hpsText:SetTextColor(HPS_COLOR[1]*0.95, HPS_COLOR[2]*0.95, HPS_COLOR[3]*0.95, 1)

    -- Separator in tooltip
    local ttSep = tt:CreateTexture(nil,"ARTWORK")
    ttSep:SetHeight(1); ttSep:SetPoint("TOPLEFT", 8, -54); ttSep:SetPoint("TOPRIGHT", -8, -54)
    ttSep:SetColorTexture(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 0.15)

    tt.ratioText = tt:CreateFontString(nil,"OVERLAY")
    EDM_SF(tt.ratioText, EDM_F(), 7.5, "")
    tt.ratioText:SetPoint("TOPLEFT", 10, -58)
    tt.ratioText:SetTextColor(TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], 0.70)

    -- Glass for the hover card, like every other popup in the addon.
    if EDM.Nova and EDM.Nova.Glass then pcall(EDM.Nova.Glass, EDM.Nova, tt) end

    -- Crosshair dots: a coloured ring with a white centre, both round.
    local function MakeDot(color)
        local outer = cv:CreateTexture(nil,"OVERLAY",nil,5)
        outer:SetSize(11,11); outer:SetTexture(DISC); outer:SetVertexColor(color[1],color[2],color[3],1); outer:Hide()
        local inner = cv:CreateTexture(nil,"OVERLAY",nil,6)
        inner:SetSize(5,5); inner:SetTexture(DISC); inner:SetVertexColor(1,1,1,1); inner:Hide()
        return outer, inner
    end
    self.dpsDot, self.dpsDotIn = MakeDot(DPS_COLOR)
    self.hpsDot, self.hpsDotIn = MakeDot(HPS_COLOR)

    -- Mouse events
    cv:EnableMouse(true)
    cv:SetScript("OnEnter", function() self._mouseOn = true end)
    cv:SetScript("OnLeave", function()
        self._mouseOn = false
        self.chV:Hide(); self.chH:Hide(); self.chTT:Hide()
        self.dpsDot:Hide(); self.dpsDotIn:Hide()
        self.hpsDot:Hide(); self.hpsDotIn:Hide()
    end)
    cv:SetScript("OnUpdate", function(_, dt)
        if not self._mouseOn or #self.dataPoints < 2 then return end
        self._crosshairElapsed = self._crosshairElapsed + dt
        if self._crosshairElapsed < self._crosshairThrottle then return end
        self._crosshairElapsed = 0
        self:UpdateCrosshair()
    end)
end

function Graph:UpdateCrosshair()
    local cv = self.canvas
    local sc = cv:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    cx, cy = cx/sc, cy/sc
    local L, B, W, H = cv:GetLeft(), cv:GetBottom(), cv:GetWidth(), cv:GetHeight()
    if not L or not B or not W or not H then return end
    local rx, ry = cx-L, cy-B
    if rx < 0 or rx > W then
        self.chV:Hide(); self.chH:Hide(); self.chTT:Hide()
        self.dpsDot:Hide(); self.dpsDotIn:Hide()
        self.hpsDot:Hide(); self.hpsDotIn:Hide()
        return
    end

    -- Lines
    self.chV:ClearAllPoints()
    self.chV:SetPoint("TOP", cv, "TOPLEFT", rx, 0)
    self.chV:SetPoint("BOTTOM", cv, "BOTTOMLEFT", rx, 0)
    self.chV:Show()
    self.chH:ClearAllPoints()
    self.chH:SetPoint("LEFT", cv, "BOTTOMLEFT", 0, ry)
    self.chH:SetPoint("RIGHT", cv, "BOTTOMRIGHT", 0, ry)
    self.chH:Show()

    -- Find closest point (binary search)
    local st = self._cachedStartTime
    local dur = mmax(self._cachedDuration, 1)
    local target = st + (rx/W)*dur
    local dp = self.dataPoints
    local lo, hi = 1, #dp
    while lo < hi do
        local mid = mfloor((lo+hi)/2)
        if dp[mid].time < target then lo = mid+1 else hi = mid end
    end
    local best = dp[lo]
    if lo > 1 and mabs(dp[lo-1].time - target) < mabs(best.time - target) then
        best = dp[lo-1]
    end

    local maxV = mmax(self._cachedMaxValue, 100)
    local dY = mmax(1, (best.dps/maxV)*H)
    local hY = mmax(1, (best.hps/maxV)*H)

    -- Dots
    self.dpsDot:ClearAllPoints()
    self.dpsDot:SetPoint("CENTER", cv, "BOTTOMLEFT", rx, dY); self.dpsDot:Show()
    self.dpsDotIn:ClearAllPoints()
    self.dpsDotIn:SetPoint("CENTER", self.dpsDot); self.dpsDotIn:Show()
    self.hpsDot:ClearAllPoints()
    self.hpsDot:SetPoint("CENTER", cv, "BOTTOMLEFT", rx, hY); self.hpsDot:Show()
    self.hpsDotIn:ClearAllPoints()
    self.hpsDotIn:SetPoint("CENTER", self.hpsDot); self.hpsDotIn:Show()

    -- Tooltip — same font-safe glyph swap as the duration label below.
    self.chTT.timeText:SetText(("|cff998866●|r  " .. FormatTime(best.time - st)))
    self.chTT.dpsText:SetText(("DPS  %s"):format(FormatValue(best.dps)))
    self.chTT.hpsText:SetText(("HPS  %s"):format(FormatValue(best.hps)))
    -- Ratio text
    local totalBoth = best.dps + best.hps
    if totalBoth > 0 then
        self.chTT.ratioText:SetText(("DPS %.0f%% / HPS %.0f%%"):format(best.dps/totalBoth*100, best.hps/totalBoth*100))
    else
        self.chTT.ratioText:SetText("")
    end
    self.chTT:ClearAllPoints()
    if rx > W*0.65 then
        self.chTT:SetPoint("TOPRIGHT", cv, "TOPLEFT", rx-14, -6)
    else
        self.chTT:SetPoint("TOPLEFT", cv, "TOPLEFT", rx+14, -6)
    end
    self.chTT:Show()
end

-- ═══════════════════════════════════════════════════════════════════════════
-- RESIZE HANDLE
-- ═══════════════════════════════════════════════════════════════════════════
function Graph:CreateResizeHandle()
    local rh = CreateFrame("Frame", nil, self.frame)
    rh:SetSize(16,16); rh:SetPoint("BOTTOMRIGHT",-1,1); rh:EnableMouse(true)
    rh.bg = rh:CreateTexture(nil,"OVERLAY"); rh.bg:SetAllPoints(); rh.bg:SetColorTexture(0,0,0,0)
    -- 3-dot triangle pattern
    for dy=0,2 do for dx=0,dy do
        local d = rh:CreateTexture(nil,"OVERLAY",nil,1)
        d:SetSize(2,2); d:SetPoint("BOTTOMRIGHT",rh,-2-dx*4,2+dy*4)
        d:SetColorTexture(ACCENT_DIM[1],ACCENT_DIM[2],ACCENT_DIM[3],0.30)
    end end
    rh:SetScript("OnMouseDown", function(_,b) if b=="LeftButton" then self.frame:StartSizing("BOTTOMRIGHT") end end)
    rh:SetScript("OnMouseUp",  function() self.frame:StopMovingOrSizing(); self:Draw() end)
    rh:SetScript("OnEnter", function(s) s.bg:SetColorTexture(ACCENT[1],ACCENT[2],ACCENT[3],0.04) end)
    rh:SetScript("OnLeave", function(s) s.bg:SetColorTexture(0,0,0,0) end)
end

-- ═══════════════════════════════════════════════════════════════════════════
-- TEXTURE POOLS
-- ═══════════════════════════════════════════════════════════════════════════
function Graph:GetLine()
    self.linePoolIdx = self.linePoolIdx + 1
    local t = self.linePool[self.linePoolIdx]
    if t then t:Show(); return t end
    t = self.canvas:CreateLine(nil, "ARTWORK", nil, 2)
    t:SetTexture(WHITE8)
    t:SetThickness(2)
    self.linePool[self.linePoolIdx] = t
    return t
end

function Graph:GetFill()
    self.fillPoolIdx = self.fillPoolIdx + 1
    local t = self.fillPool[self.fillPoolIdx]
    if t then t:Show(); return t end
    t = self.canvas:CreateTexture(nil, "ARTWORK", nil, 1)
    t:SetTexture(WHITE8)
    self.fillPool[self.fillPoolIdx] = t
    return t
end

function Graph:ReleasePools()
    for i=1,#self.linePool do self.linePool[i]:Hide() end
    self.linePoolIdx = 0
    for i=1,#self.fillPool do self.fillPool[i]:Hide() end
    self.fillPoolIdx = 0
end

-- ═══════════════════════════════════════════════════════════════════════════
-- DATA
-- ═══════════════════════════════════════════════════════════════════════════
function Graph:AddDataPoint(ts, dps, hps)
    local dp = self.dataPoints
    dp[#dp+1] = { time=ts, dps=dps, hps=hps }
    local excess = #dp - self.maxPoints
    if excess > 0 then
        -- Batch shift instead of repeated table.remove(dp, 1)
        local newLen = #dp - excess
        for i = 1, newLen do
            dp[i] = dp[i + excess]
        end
        for i = newLen + 1, #dp do
            dp[i] = nil
        end
    end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- DRAWING
-- ═══════════════════════════════════════════════════════════════════════════

-- Layered area fill with gradient fade
function Graph:DrawFill(pts, r, g, b, peakAlpha)
    local n = #pts
    local step = n > 500 and 3 or (n > 200 and 2 or 1)
    for i = 1+step, n, step do
        local p1 = pts[mmax(1, i-step)]
        local p2 = pts[i]
        local sw = mmax(1, p2.x - p1.x)
        local avgY = (p1.y + p2.y) / 2
        if avgY > 1 then
            local t = self:GetFill()
            t:ClearAllPoints()
            t:SetPoint("BOTTOMLEFT", self.canvas, "BOTTOMLEFT", p1.x, 0)
            t:SetSize(sw, avgY)
            -- Gradient: transparent at bottom → colored at curve height
            EDM_SG(t, "VERTICAL", r*0.5, g*0.5, b*0.5, 0, r, g, b, peakAlpha)
        end
    end
end

-- Line series with multi-layer glow for neon effect
function Graph:DrawCurve(pts, r, g, b, alpha, thickness, glowR, glowG, glowB)
    local last = nil
    local nPts = #pts
    local skipGlow = nPts > 400
    local skipOuter = nPts > 250

    for _, pt in ipairs(pts) do
        if last then
            -- Layer 1: Outer glow (wide, very faint)
            if not skipOuter then
                local g1 = self:GetLine()
                g1:SetVertexColor(glowR or r, glowG or g, glowB or b, alpha * 0.06)
                g1:SetThickness(thickness + 10)
                g1:ClearAllPoints()
                g1:SetStartPoint("BOTTOMLEFT", self.canvas, last.x, last.y)
                g1:SetEndPoint("BOTTOMLEFT", self.canvas, pt.x, pt.y)
            end
            -- Layer 2: Inner glow (medium, subtle)
            if not skipGlow then
                local g2 = self:GetLine()
                g2:SetVertexColor(glowR or r, glowG or g, glowB or b, alpha * 0.12)
                g2:SetThickness(thickness + 4)
                g2:ClearAllPoints()
                g2:SetStartPoint("BOTTOMLEFT", self.canvas, last.x, last.y)
                g2:SetEndPoint("BOTTOMLEFT", self.canvas, pt.x, pt.y)
            end
            -- Layer 3: Core line
            local ln = self:GetLine()
            ln:SetVertexColor(r, g, b, alpha)
            ln:SetThickness(thickness)
            ln:ClearAllPoints()
            ln:SetStartPoint("BOTTOMLEFT", self.canvas, last.x, last.y)
            ln:SetEndPoint("BOTTOMLEFT", self.canvas, pt.x, pt.y)
        end
        last = pt
    end
end

-- Main draw
function Graph:Draw()
    if not self.frame or not self.frame:IsShown() then return end
    self:ReleasePools()
    self:LayoutGrid()

    if #self.dataPoints < 2 then
        if self.noDataLabel then self.noDataLabel:Show() end
        if self.noDataSub then self.noDataSub:Show() end
        self:LayoutAxisLabels(100, 60)
        if self.durationLabel then self.durationLabel:SetText("") end
        self:HidePulse()
        return
    end
    if self.noDataLabel then self.noDataLabel:Hide() end
    if self.noDataSub then self.noDataSub:Hide() end

    local W = self.canvas:GetWidth() or 300
    local H = self.canvas:GetHeight() or 150
    if W < 2 or H < 2 then return end

    -- Compute ranges
    local maxD, maxH = 0, 0
    local t0 = self.dataPoints[1].time
    local tN = self.dataPoints[#self.dataPoints].time
    local dur = mmax(tN - t0, 1)

    for _, p in ipairs(self.dataPoints) do
        if p.dps > maxD then maxD = p.dps end
        if p.hps > maxH then maxH = p.hps end
    end
    local maxV = mmax(maxD, maxH)
    if maxV == 0 then maxV = 100 end
    -- Round up with 10% headroom
    local mag = 10 ^ mfloor(math.log10(maxV))
    maxV = mceil(maxV * 1.1 / mag) * mag

    self._cachedMaxValue = maxV
    self._cachedDuration = dur
    self._cachedStartTime = t0
    self:LayoutAxisLabels(maxV, dur)

    if self.durationLabel then
        -- v2.4.19: the previous "\xE2\x8F\xB1" prefix (U+23F1 stopwatch)
        -- isn't in WoW's default font glyph set, so it rendered as the
        -- literal byte sequence "xE2x8FxB1" at the bottom-right.
        -- Switched to the always-available bullet glyph + color tag.
        self.durationLabel:SetText(((EDM.UI and EDM.UI.CLOCK_ICON) or "|cff998866●|r") .. "  " .. FormatTime(dur))
    end

    local lw = EDM.db and EDM.db.profile.graph and EDM.db.profile.graph.lineWidth or 2.5
    local nPts = #self.dataPoints

    -- Build pixel-space point arrays
    local rawD, rawH = {}, {}
    for i, p in ipairs(self.dataPoints) do
        local nx = (p.time - t0) / dur
        rawD[i] = { x = nx*W, y = mmax(0, (p.dps/maxV)*H) }
        rawH[i] = { x = nx*W, y = mmax(0, (p.hps/maxV)*H) }
    end

    -- Smooth
    local seg = nPts > 200 and 2 or (nPts > 50 and 3 or 4)
    local sD = SmoothPoints(rawD, seg)
    local sH = SmoothPoints(rawH, seg)

    -- 1) Area fills (behind everything, subtle gradient)
    -- A fuller wash under each curve now that the chart has no box behind it.
    self:DrawFill(sH, HPS_COLOR[1], HPS_COLOR[2], HPS_COLOR[3], 0.12)
    self:DrawFill(sD, DPS_COLOR[1], DPS_COLOR[2], DPS_COLOR[3], 0.16)

    -- 2) Lines (HPS behind DPS) with glow
    self:DrawCurve(sH, HPS_COLOR[1], HPS_COLOR[2], HPS_COLOR[3], 0.85, lw,
                   HPS_GLOW[1], HPS_GLOW[2], HPS_GLOW[3])
    self:DrawCurve(sD, DPS_COLOR[1], DPS_COLOR[2], DPS_COLOR[3], 0.95, lw,
                   DPS_GLOW[1], DPS_GLOW[2], DPS_GLOW[3])

    -- 2b) Markers
    self:DrawMarkers(t0, dur, W)

    -- 3) Live pulse dots at the end of each line
    local lastD = sD[#sD]
    local lastH = sH[#sH]
    if lastD then
        self.pulseDPS:ClearAllPoints()
        self.pulseDPS:SetPoint("CENTER", self.canvas, "BOTTOMLEFT", lastD.x, lastD.y)
        self.pulseDPS:Show()
        self.pulseDPSGlow:ClearAllPoints()
        self.pulseDPSGlow:SetPoint("CENTER", self.pulseDPS)
        self.pulseDPSGlow:Show()
    end
    if lastH and lastH.y > 1 then
        self.pulseHPS:ClearAllPoints()
        self.pulseHPS:SetPoint("CENTER", self.canvas, "BOTTOMLEFT", lastH.x, lastH.y)
        self.pulseHPS:Show()
        self.pulseHPSGlow:ClearAllPoints()
        self.pulseHPSGlow:SetPoint("CENTER", self.pulseHPS)
        self.pulseHPSGlow:Show()
    else
        self.pulseHPS:Hide(); self.pulseHPSGlow:Hide()
    end
end

function Graph:HidePulse()
    if self.pulseDPS then self.pulseDPS:Hide() end
    if self.pulseDPSGlow then self.pulseDPSGlow:Hide() end
    if self.pulseHPS then self.pulseHPS:Hide() end
    if self.pulseHPSGlow then self.pulseHPSGlow:Hide() end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- UPDATE (called from Core timer)
-- ═══════════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════════════════════
-- MARKERS: deaths, boss pull and kill, drawn as small glyphs along the bottom
-- ═══════════════════════════════════════════════════════════════════════════
Graph.markers = {}
local MARKER_FILE = { death = "marker_death", kill = "marker_kill", pull = "marker_pull" }
local MAX_MARKERS = 60

function Graph:AddMarker(kind, ts)
    local m = self.markers
    m[#m + 1] = { kind = kind, time = ts or GetTime() }
    if #m > MAX_MARKERS then table.remove(m, 1) end
    if self.frame and self.frame:IsShown() then self:Draw() end
end

function Graph:DrawMarkers(t0, dur, W)
    local pool = self._markerPool
    if not pool then pool = {}; self._markerPool = pool end
    local used = 0
    for _, m in ipairs(self.markers) do
        local x = (m.time - t0) / dur
        -- a little before the first point still belongs at its left edge (a
        -- boss is pulled just before the numbers start)
        if x >= -0.03 and x <= 1.01 then
            used = used + 1
            local tex = pool[used]
            if not tex then
                tex = self.canvas:CreateTexture(nil, "OVERLAY")
                tex:SetSize(12, 12)
                pool[used] = tex
            end
            tex:ClearAllPoints()
            tex:SetPoint("BOTTOM", self.canvas, "BOTTOMLEFT", mmax(0, mmin(1, x)) * W, 2)
            tex:SetTexture("Interface\\AddOns\\EpicDamageMeter\\Textures\\" .. (MARKER_FILE[m.kind] or "marker_phase"))
            tex:Show()
        end
    end
    for i = used + 1, #pool do pool[i]:Hide() end
end

-- Events that become markers (registered at load).
do
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("ENCOUNTER_START")
    ev:RegisterEvent("ENCOUNTER_END")
    ev:RegisterEvent("PLAYER_DEAD")
    ev:SetScript("OnEvent", function(_, event, _, _, _, _, success)
        if event == "ENCOUNTER_START" then
            Graph:AddMarker("pull")
        elseif event == "ENCOUNTER_END" then
            if success == 1 or success == true then Graph:AddMarker("kill") end
        elseif event == "PLAYER_DEAD" then
            -- with a combat log the database reports every death (below);
            -- without one, your own is all there is
            if not EDM.hasCombatLog then Graph:AddMarker("death") end
        end
    end)

    -- Deaths of the group, from the database where it records them.
    local DB = EDM.Database
    if DB and DB.RecordDeath and not DB._edmGraphHook then
        DB._edmGraphHook = true
        local orig = DB.RecordDeath
        DB.RecordDeath = function(self, segment, timestamp, victimGuid, ...)
            local r1, r2 = orig(self, segment, timestamp, victimGuid, ...)
            local a = segment and segment.actors and victimGuid and segment.actors[victimGuid]
            if a and not a.isEnemy then pcall(Graph.AddMarker, Graph, "death") end
            return r1, r2
        end
    end
end

function Graph:Update()
    local now = GetTime()
    if now - self.lastUpdate < self.updateInterval then return end
    self.lastUpdate = now

    local Core = EDM.Core or EDM
    if not Core or not Core.inCombat then
        if self.frame and self.frame:IsShown() then self:Draw() end
        return
    end

    local dps, hps = 0, 0

    -- Strategy 1: Database (Classic — real numbers from CLEU parsing)
    local DB = EDM.Database
    if DB and DB.Data then
        local seg = DB.Data.currentSegment
        if seg then
            local dur = DB:GetSegmentDuration(seg)
            if dur >= 0.5 then
                -- Wash through tonumber to strip SecretValue taint (PvP arenas)
                local totalDmg = tonumber(tostring(seg.totalDamage or 0)) or 0
                local totalHeal = tonumber(tostring(seg.totalHealing or 0)) or 0
                if totalDmg > 0 or totalHeal > 0 then
                    dps = totalDmg / dur
                    hps = totalHeal / dur
                end
            end
        end
    end

    -- Strategy 2: Read values fed by the tracker (Retail — same data the bars display)
    if dps == 0 and hps == 0 and EDM.UI then
        -- Wash through tonumber to strip SecretValue taint (PvP arenas)
        dps = tonumber(tostring(EDM.UI._graphDPS or 0)) or 0
        hps = tonumber(tostring(EDM.UI._graphHPS or 0)) or 0
    end

    if dps > 0 or hps > 0 then
        self:AddDataPoint(now, dps, hps)
        self:UpdateLegendValues(dps, hps)
    end
    if self.frame and self.frame:IsShown() then self:Draw() end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- CLEAR / TOGGLE / SHOW / HIDE
-- ═══════════════════════════════════════════════════════════════════════════
function Graph:Clear()
    wipe(self.dataPoints)
    wipe(self.markers)
    self:ReleasePools()
    self:HidePulse()
    self.peakDPS = 0; self.peakHPS = 0
    self:UpdatePeakText()
    if self.durationLabel then self.durationLabel:SetText("") end
    self:UpdateLegendValues(0, 0)
end

function Graph:Toggle()
    if not self.frame then return end
    if self.frame:IsShown() then
        self.frame:Hide()
        if EDM.db and EDM.db.profile.graph then EDM.db.profile.graph.enabled = false end
    else
        self.frame:Show()
        if EDM.db and EDM.db.profile.graph then EDM.db.profile.graph.enabled = true end
        self:Draw()
    end
end

function Graph:Show()
    if self.frame then self.frame:Show(); self:Draw() end
end

function Graph:Hide()
    if self.frame then self.frame:Hide() end
end
