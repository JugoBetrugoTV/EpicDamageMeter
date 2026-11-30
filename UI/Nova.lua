--[[
    EpicDamageMeter - Nova
    The frame every skin is drawn in: a rounded glass window with a soft
    shadow, pill-shaped bars with round icons and rank badges, and a
    segmented toolbar whose active chip takes the colour of the current mode.
    The skin supplies the palette -- window and edge colours, accent, bar
    texture, fonts -- and Nova supplies the shape. "Nova" itself is also a
    skin: the palette this frame was designed around.

    Drawn as a layer over the regular window and bar code rather than by
    rewriting it. The "Rounded Glass Frame" switch under Appearance turns it
    off, which hides everything here and restores the flat frames.

    Nothing here reads a meter value. Bar ends follow the status bar's own
    fill texture through anchors, so the engine places them -- which keeps
    this safe with the protected values the current clients hand out.
]]

local ADDON_NAME, EDM = ...

local Nova = {}
EDM.Nova = Nova

local UI    = EDM.UI
local Skins = EDM.Skins
local LSM   = LibStub("LibSharedMedia-3.0")

local TEX    = "Interface\\AddOns\\EpicDamageMeter\\Textures\\"
local WHITE  = "Interface\\Buttons\\WHITE8X8"
local DISC   = TEX .. "nova_disc"
local CAP    = TEX .. "nova_cap"
local MID    = TEX .. "nova_mid"
local CORNER = TEX .. "nova_corner"
local RING   = TEX .. "nova_ring"

local RADIUS = 8    -- window corner radius (the textures are drawn for 8)
local SHADOW = 14   -- shadow reach outside the window (likewise baked in)
local PAD    = 7    -- horizontal inset of the bar area

LSM:Register("statusbar", "EDM Nova", MID)

-- ── Skin entry ──────────────────────────────────────────────────────────────
-- Same shape as every other skin, so the settings, the skin grid and the
-- setup wizard all handle it without knowing it is special.
Skins.list["Nova"] = {
    name = "Nova",
    description = "Rounded glass window, soft shadow, pill bars",

    window = {
        background = WHITE,
        backgroundColor = { r = 0.055, g = 0.060, b = 0.080, a = 0.93 },
        border = WHITE,
        borderColor = { r = 1, g = 1, b = 1, a = 0.09 },
        borderSize = 1,
        borderStyle = "thin",
        inset = 0,
        cornerRadius = RADIUS,
    },

    titleBar = {
        background = WHITE,
        backgroundColor = { r = 0, g = 0, b = 0, a = 0 },
        height = 24,
        font = "Fonts\\ARIALN.TTF",
        fontSize = 12,
        fontFlags = "",
        fontColor = { r = 0.92, g = 0.94, b = 0.98, a = 1 },
        style = "flat",
        accentColor = { r = 0.45, g = 0.58, b = 1.00, a = 1 },
        accentHeight = 0,
    },

    bar = {
        texture = "EDM Nova",
        fallbackTexture = "Interface\\TargetingFrame\\UI-StatusBar",
        height = 20,
        spacing = 3,
        backgroundColor = { r = 1, g = 1, b = 1, a = 0 },
        font = "Fonts\\ARIALN.TTF",
        fontSize = 11,
        fontFlags = "",
        fontColor = { r = 0.95, g = 0.96, b = 0.99, a = 1 },
        rankFont = "Fonts\\ARIALN.TTF",
        rankFontSize = 9,
        iconSize = 18,
        padding = 2,
        showShadow = false,
        glowOnHover = false,
        glowColor = { r = 1, g = 1, b = 1, a = 0 },
        barStyle = "flat",
        borderStyle = "none",
        borderColor = { r = 0, g = 0, b = 0, a = 0 },
        iconStyle = "round",
        valuePosition = "right",
        textShadow = true,
        classColorBg = false,
        barFillAlpha = 0.92,
    },

    effects = {
        overlay = "none",
        sparkColor = { r = 0.85, g = 0.90, b = 1.0 },
        sparkIntensity = 0.5,
        animSpeed = 0.35,
        animStyle = "smooth",
        flashColor = { r = 1, g = 1, b = 1 },
        hoverStyle = "subtle",
        iconShape = "square",   -- cropped round by Nova's own mask
        valuePosition = "right",
        rankStyle = "number",
        bgStyle = "solid",
        bgDirection = "VERTICAL",
    },

    tooltip = {
        background = WHITE,
        backgroundColor = { r = 0.060, g = 0.065, b = 0.085, a = 0.97 },
        borderColor = { r = 0.26, g = 0.28, b = 0.36, a = 1 },
        headerFont = "Fonts\\ARIALN.TTF",
        headerFontSize = 13,
        headerFontFlags = "",
        font = "Fonts\\ARIALN.TTF",
        fontSize = 11,
        fontFlags = "",
        padding = 10,
    },

    scrollbar = {
        width = 5,
        backgroundColor = { r = 1, g = 1, b = 1, a = 0.04 },
        thumbColor = { r = 1, g = 1, b = 1, a = 0.18 },
        thumbHoverColor = { r = 0.45, g = 0.58, b = 1.0, a = 0.9 },
    },

    button = {
        backgroundColor = { r = 1, g = 1, b = 1, a = 0.05 },
        hoverColor = { r = 0.45, g = 0.58, b = 1.0, a = 0.22 },
        pressedColor = { r = 0, g = 0, b = 0, a = 0.3 },
        font = "Fonts\\ARIALN.TTF",
        fontSize = 10,
        fontFlags = "",
    },

    graph = {
        backgroundColor = { r = 0.045, g = 0.050, b = 0.065, a = 0.95 },
        gridColor = { r = 1, g = 1, b = 1, a = 0.06 },
        lineWidth = 2,
        damageColor = { r = 1.00, g = 0.45, b = 0.30, a = 1 },
        healingColor = { r = 0.30, g = 0.90, b = 0.55, a = 1 },
        legendFont = "Fonts\\ARIALN.TTF",
        legendFontSize = 10,
    },
}

-- "Epic": the default. Nova's frame, drawn from the finished artwork in
-- Textures/kit_* (see the Kit section below) rather than tinted shapes. The
-- palette here is the artwork's own, so text and accents sit right on it.
do
    local epic = EDM.Utils.DeepCopy(Skins.list["Nova"])
    epic.name = "Epic"
    epic.description = "Graphite panels in the logo's flame and gold, finished artwork"
    epic.window.backgroundColor = { r = 0.059, g = 0.071, b = 0.094, a = 0.95 }
    epic.window.borderColor = { r = 0.17, g = 0.20, b = 0.27, a = 1 }
    -- The accent is the logo's flame orange (Constants C.BRAND).
    local brand = EDM.Constants.BRAND
    local o = brand.orange
    epic.titleBar.accentColor = { r = o.r, g = o.g, b = o.b, a = 1 }
    epic.titleBar.fontColor = { r = 0.93, g = 0.95, b = 0.98, a = 1 }
    epic.bar.texture = "EDM Modern"
    -- Rows are cards with a ring, an icon and a slim bar (Nova:KitRow);
    -- they need a little more height and air than Nova's pills.
    epic.bar.height = 22
    epic.bar.spacing = 4
    epic.bar.fontSize = 12
    -- The default font (Constants C.DEFAULT_FONT_PATH: Liberation Sans Bold,
    -- the game font on Chinese and Korean clients) for every text the skin
    -- sets: rows, title, tooltip.
    local font = EDM.Constants.DEFAULT_FONT_PATH
    epic.bar.font = font
    epic.bar.rankFont = font
    epic.titleBar.font = font
    epic.tooltip.font = font
    epic.tooltip.headerFont = font
    epic.tooltip.backgroundColor = { r = 0.050, g = 0.058, b = 0.078, a = 0.97 }
    epic.tooltip.borderColor = { r = o.r, g = o.g, b = o.b, a = 1 }
    epic.scrollbar.thumbHoverColor = { r = o.r, g = o.g, b = o.b, a = 0.9 }
    epic.button.hoverColor = { r = o.r, g = o.g, b = o.b, a = 0.22 }
    Skins.list["Epic"] = epic
end

-- Skin pickers list Epic and Nova first; everything after them stays
-- alphabetical.
local SKIN_FIRST = { Epic = 1, Nova = 2 }
function Skins.NameOrder(a, b)
    local pa, pb = SKIN_FIRST[a] or 99, SKIN_FIRST[b] or 99
    if pa ~= pb then return pa < pb end
    return a < b
end

function Nova:IsActive()
    local p = EDM.db and EDM.db.profile
    return not (p and p.display and p.display.flatFrame)
end

-- The current skin's accent: tints the rules, the logo, the bar tracks and
-- the popup edges, which is most of what makes one skin read differently
-- from another once they share a frame.
function Nova:Accent()
    local tbdb = EDM.db and EDM.db.profile and EDM.db.profile.titleBar
    local skin = Skins:Get()
    local c = (tbdb and tbdb.accentColor) or (skin and skin.titleBar and skin.titleBar.accentColor)
    if c and c.r then return c.r, c.g, c.b end
    return 0.45, 0.58, 1.0
end

-- ── Small builders ──────────────────────────────────────────────────────────

-- A pill: two half-disc caps and a body between them. The caps are exactly
-- half as wide as the pill is tall, so the round ends never stretch.
local function NewPill(parent, layer, sublevel)
    local p = {}
    p.l = parent:CreateTexture(nil, layer, nil, sublevel)
    p.l:SetTexture(CAP)
    p.r = parent:CreateTexture(nil, layer, nil, sublevel)
    p.r:SetTexture(CAP)
    p.r:SetTexCoord(1, 0, 0, 1)
    p.m = parent:CreateTexture(nil, layer, nil, sublevel)
    p.m:SetTexture(MID)
    p.m:SetPoint("TOPLEFT", p.l, "TOPRIGHT")
    p.m:SetPoint("BOTTOMRIGHT", p.r, "BOTTOMLEFT")
    return p
end

local function PillColor(p, r, g, b, a)
    p.l:SetVertexColor(r, g, b, a)
    p.m:SetVertexColor(r, g, b, a)
    p.r:SetVertexColor(r, g, b, a)
end

local function PillShown(p, shown)
    p.l:SetShown(shown)
    p.m:SetShown(shown)
    p.r:SetShown(shown)
end

-- Stretch a pill across `frame` from x1 (from the left) to x2 (from the
-- right, so usually <= 0), vertically centred, `h` tall.
local function PillSpan(p, frame, x1, x2, h)
    local w = h / 2
    p.l:ClearAllPoints()
    p.l:SetSize(w, h)
    p.l:SetPoint("LEFT", frame, "LEFT", x1, 0)
    p.r:ClearAllPoints()
    p.r:SetSize(w, h)
    p.r:SetPoint("RIGHT", frame, "RIGHT", x2, 0)
end

-- A rounded rectangle (corner radius 8): four quarter discs and three bands,
-- inset into `frame` by (x1, y1) from its top-left and (x2, y2) from its
-- bottom-right. Fill only -- no shadow, no edge.
local function NewRound(frame, layer, sublevel, x1, y1, x2, y2)
    local o = { parts = {} }
    local function corner(point, dx, dy)
        local t = frame:CreateTexture(nil, layer, nil, sublevel)
        t:SetTexture(TEX .. "nova_corner")
        t:SetSize(8, 8)
        t:SetPoint(point, frame, point, dx, dy)
        local c = ({ TOPLEFT = { 0, 1, 0, 1 }, TOPRIGHT = { 1, 0, 0, 1 },
                     BOTTOMLEFT = { 0, 1, 1, 0 }, BOTTOMRIGHT = { 1, 0, 1, 0 } })[point]
        t:SetTexCoord(c[1], c[2], c[3], c[4])
        o.parts[#o.parts + 1] = t
        return t
    end
    x1, y1, x2, y2 = x1 or 0, y1 or 0, x2 or 0, y2 or 0
    local tl = corner("TOPLEFT", x1, -y1)
    local tr = corner("TOPRIGHT", -x2, -y1)
    local bl = corner("BOTTOMLEFT", x1, y2)
    local br = corner("BOTTOMRIGHT", -x2, y2)
    local function band(a1, r1, p1, a2, r2, p2)
        local t = frame:CreateTexture(nil, layer, nil, sublevel)
        t:SetTexture("Interface\\Buttons\\WHITE8X8")
        t:SetPoint(a1, r1, p1)
        t:SetPoint(a2, r2, p2)
        o.parts[#o.parts + 1] = t
    end
    band("TOPLEFT", tl, "TOPRIGHT", "BOTTOMRIGHT", tr, "BOTTOMLEFT")
    band("TOPLEFT", bl, "TOPRIGHT", "BOTTOMRIGHT", br, "BOTTOMLEFT")
    band("TOPLEFT", tl, "BOTTOMLEFT", "BOTTOMRIGHT", br, "TOPRIGHT")
    return o
end

local function RoundColor(o, r, g, b, a)
    for _, t in ipairs(o.parts) do t:SetVertexColor(r, g, b, a) end
end

local function RoundShown(o, shown)
    for _, t in ipairs(o.parts) do t:SetShown(shown) end
end

-- Shared with the settings dialog and the graph (UI/ConfigNova.lua).
Nova.NewPill, Nova.PillColor, Nova.PillSpan, Nova.PillShown = NewPill, PillColor, PillSpan, PillShown
Nova.NewRound, Nova.RoundColor, Nova.RoundShown = NewRound, RoundColor, RoundShown
Nova.DISC, Nova.CAP, Nova.MID = DISC, CAP, MID

-- ── Kit ─────────────────────────────────────────────────────────────────────
-- The "Epic" skin draws Nova's shapes from finished artwork (Textures/kit_*)
-- instead of tinting white shapes in code. The art is cut by
-- Art/convert_icons.py into two layouts, and the numbers below must match it:
--   nine:  square texture, corners of 1/4 of its size; drawn as 9 pieces so
--          it stretches to any window without bending the corners
--   three: caps as wide as the texture is tall at both ends, middle stretches;
--          drawn with caps as wide as the drawn height, so ends stay round

local KIT_SKIN = "Epic"
local NINE_UV = 0.25

-- Cap width in texture coordinates: texture height / texture width.
local THREE_UV = {
    kit_titlebar = 0.125, kit_footer = 0.125, kit_section = 0.125, kit_colheader = 0.0625,
    kit_menuhl = 0.125, kit_navsel = 0.125, kit_track = 0.125, kit_trackhover = 0.125,
    kit_chip = 0.25, kit_chip_hover = 0.25, kit_chip_on = 0.25,
    kit_button = 0.25, kit_button_hover = 0.25, kit_button_on = 0.25,
    kit_tab = 0.25, kit_tab_hover = 0.25, kit_tab_on = 0.25,
    kit_dropdown = 0.25, kit_input = 0.25, kit_slider_track = 0.125, kit_slider_fill = 0.125,
}

function Nova:KitOn()
    if not self:IsActive() then return false end
    local p = EDM.db and EDM.db.profile
    return (p and p.skin) == KIT_SKIN
end

local function NewNine(f, name, layer, sublevel)
    local o = { parts = {} }
    local c = { { 0, NINE_UV }, { NINE_UV, 1 - NINE_UV }, { 1 - NINE_UV, 1 } }
    for j = 1, 3 do
        for i = 1, 3 do
            local t = f:CreateTexture(nil, layer, nil, sublevel)
            t:SetTexture(TEX .. name)
            t:SetTexCoord(c[i][1], c[i][2], c[j][1], c[j][2])
            t:Hide()
            o.parts[#o.parts + 1] = t
        end
    end
    return o
end

-- Lay a nine over `frame`, inset by (l, t, r, b); `c` is the drawn corner.
local function NineSpan(o, frame, c, l, t, r, b)
    l, t, r, b = l or 0, t or 0, r or 0, b or 0
    local tl, tc, tr, ml, mc, mr, bl, bc, br = unpack(o.parts)
    for _, p in ipairs(o.parts) do p:ClearAllPoints() end
    tl:SetSize(c, c); tl:SetPoint("TOPLEFT", frame, "TOPLEFT", l, -t)
    tr:SetSize(c, c); tr:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -r, -t)
    bl:SetSize(c, c); bl:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", l, b)
    br:SetSize(c, c); br:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -r, b)
    tc:SetPoint("TOPLEFT", tl, "TOPRIGHT");    tc:SetPoint("BOTTOMRIGHT", tr, "BOTTOMLEFT")
    bc:SetPoint("TOPLEFT", bl, "TOPRIGHT");    bc:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT")
    ml:SetPoint("TOPLEFT", tl, "BOTTOMLEFT");  ml:SetPoint("BOTTOMRIGHT", bl, "TOPRIGHT")
    mr:SetPoint("TOPLEFT", tr, "BOTTOMLEFT");  mr:SetPoint("BOTTOMRIGHT", br, "TOPRIGHT")
    mc:SetPoint("TOPLEFT", tl, "BOTTOMRIGHT"); mc:SetPoint("BOTTOMRIGHT", br, "TOPLEFT")
end

local function NineShown(o, shown)
    for _, p in ipairs(o.parts) do p:SetShown(shown) end
end

local function NineAlpha(o, a)
    for _, p in ipairs(o.parts) do p:SetAlpha(a) end
end

local function NineFile(o, name)
    if o.file == name then return end
    o.file = name
    for _, p in ipairs(o.parts) do p:SetTexture(TEX .. name) end
end

local function NewThree(parent, name, layer, sublevel)
    local o = {}
    o.l = parent:CreateTexture(nil, layer, nil, sublevel)
    o.m = parent:CreateTexture(nil, layer, nil, sublevel)
    o.r = parent:CreateTexture(nil, layer, nil, sublevel)
    o.m:SetPoint("TOPLEFT", o.l, "TOPRIGHT")
    o.m:SetPoint("BOTTOMRIGHT", o.r, "BOTTOMLEFT")
    o.l:Hide(); o.m:Hide(); o.r:Hide()
    o.file = nil
    local function file(n)
        if o.file == n then return end
        o.file = n
        local uv = THREE_UV[n] or 0.25
        o.l:SetTexture(TEX .. n); o.l:SetTexCoord(0, uv, 0, 1)
        o.m:SetTexture(TEX .. n); o.m:SetTexCoord(uv, 1 - uv, 0, 1)
        o.r:SetTexture(TEX .. n); o.r:SetTexCoord(1 - uv, 1, 0, 1)
    end
    o.SetFile = file
    file(name)
    return o
end

-- Stretch a three across `frame` from x1 (from the left) to x2 (from the
-- right, usually <= 0), `h` tall. `edge` is "TOP", "BOTTOM" or nil (centred).
local function ThreeSpan(o, frame, x1, x2, h, edge, dy)
    local e = edge or ""
    o.l:ClearAllPoints(); o.l:SetSize(h, h)
    o.l:SetPoint(e .. "LEFT", frame, e .. "LEFT", x1, dy or 0)
    o.r:ClearAllPoints(); o.r:SetSize(h, h)
    o.r:SetPoint(e .. "RIGHT", frame, e .. "RIGHT", x2, dy or 0)
end

local function ThreeShown(o, shown)
    o.l:SetShown(shown); o.m:SetShown(shown); o.r:SetShown(shown)
end

local function ThreeColor(o, r, g, b, a)
    o.l:SetVertexColor(r, g, b, a); o.m:SetVertexColor(r, g, b, a); o.r:SetVertexColor(r, g, b, a)
end

-- Accent pieces (the active chip) are coloured artwork: desaturated first,
-- then tinted, so the shading survives and the colour is the mode's own.
local function ThreeTint(o, r, g, b, a)
    for _, t in ipairs({ o.l, o.m, o.r }) do
        if t.SetDesaturated then t:SetDesaturated(r ~= nil) end
    end
    ThreeColor(o, r or 1, g or 1, b or 1, a or 1)
end

local function NineTint(o, r, g, b, a)
    for _, p in ipairs(o.parts) do
        if p.SetDesaturated then p:SetDesaturated(r ~= nil) end
        p:SetVertexColor(r or 1, g or 1, b or 1, a or 1)
    end
end

-- A toolbar chip as in the design: a panel, a small icon on the left, the
-- label, a chevron on the right. Parented to the button so it moves with it.
local function NewChip(btn, name)
    local c = {}
    c.nine = NewNine(btn, name, "BACKGROUND", 1)
    c.icon = btn:CreateTexture(nil, "ARTWORK")
    c.icon:SetSize(11, 11)
    c.icon:Hide()
    c.chev = btn:CreateTexture(nil, "ARTWORK")
    c.chev:SetTexture(TEX .. "kit_chevron")
    c.chev:SetSize(10, 10)
    c.chev:Hide()
    return c
end

local function ChipShown(c, shown)
    NineShown(c.nine, shown)
    c.icon:SetShown(shown)
    c.chev:SetShown(shown)
end

local function ChipLayout(c, btn, iconFile)
    NineSpan(c.nine, btn, 6, -3, -1, -3, -1)
    c.icon:ClearAllPoints()
    c.icon:SetPoint("LEFT", btn, "LEFT", 3, 0)
    if iconFile then c.icon:SetTexture(iconFile) end
    c.chev:ClearAllPoints()
    c.chev:SetPoint("RIGHT", btn, "RIGHT", -1, 0)
end

-- Mode -> its icon file (Textures/mode_*), the same icons as the mode menu.
-- Built from names so a mode a client does not define is simply skipped.
local MODE_FILE = {}
do
    local DM = EDM.Constants and EDM.Constants.DISPLAY_MODE or {}
    for _, e in ipairs({
        { "DAMAGE_DONE", "damage" }, { "DPS", "dps" }, { "DAMAGE_TAKEN", "damagetaken" },
        { "ENEMY_DAMAGE_TAKEN", "enemydamage" }, { "AVOIDABLE_DAMAGE_TAKEN", "avoidable" },
        { "HEALING_DONE", "healing" }, { "HPS", "hps" }, { "OVERHEALING", "overhealing" },
        { "HEALING_TAKEN", "healingtaken" }, { "ABSORBS", "absorbs" }, { "POTIONS", "potions" },
        { "INTERRUPTS", "interrupts" }, { "DISPELS", "dispels" }, { "DEATHS", "deaths" },
        { "THREAT", "threat" }, { "CASTS", "casts" }, { "CC_BREAKS", "ccbreaks" },
        { "RESURRECTS", "resurrects" }, { "FRIENDLY_FIRE", "friendlyfire" },
        { "KILLING_BLOWS", "killingblows" }, { "VOIDZONE_DAMAGE", "voidzones" },
        { "DAMAGE_TAKEN_BY_SPELL", "spelldamage" }, { "ABSORBED_HEALING", "absorbedhealing" },
        { "ENEMY_HEALING", "enemyhealing" }, { "BUFF_UPTIME", "buffuptime" },
        { "DEBUFF_UPTIME", "debuffuptime" }, { "DEFENSIVE_COOLDOWNS", "defensives" },
        { "OTHER_RESOURCES", "otherresources" }, { "ALTERNATE_POWER", "otherresources" },
    }) do
        local id = DM[e[1]]
        if id ~= nil then MODE_FILE[id] = TEX .. "mode_" .. e[2] end
    end
end

-- Vertical twin of the three-piece strip (Textures/kit_scroll_*: 16 x 128,
-- caps 16 high at the top and the bottom): used for the row list's scroll
-- indicator.
local function NewThreeV(parent, name, layer, sublevel)
    local o = {}
    local uv = 0.125                      -- cap height / texture height (16 / 128)
    local function part(v0, v1)
        local t = parent:CreateTexture(nil, layer, nil, sublevel)
        t:SetTexture(TEX .. name)
        t:SetTexCoord(0, 1, v0, v1)
        t:Hide()
        return t
    end
    o.t, o.m, o.b = part(0, uv), part(uv, 1 - uv), part(1 - uv, 1)
    o.m:SetPoint("TOPLEFT", o.t, "BOTTOMLEFT")
    o.m:SetPoint("BOTTOMRIGHT", o.b, "TOPRIGHT")
    return o
end

-- Place a vertical strip `w` wide at `right` px from the right edge of
-- `frame`, from `top` to `bottom` px below / above its top / bottom edge.
local function ThreeVSpan(o, frame, right, top, bottom, w)
    o.t:ClearAllPoints(); o.t:SetSize(w, w)
    o.t:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -right, -top)
    o.b:ClearAllPoints(); o.b:SetSize(w, w)
    o.b:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -right, bottom)
end

local function ThreeVShown(o, shown)
    o.t:SetShown(shown); o.m:SetShown(shown); o.b:SetShown(shown)
end

Nova.NewNine, Nova.NineSpan, Nova.NineShown, Nova.NineAlpha, Nova.NineFile = NewNine, NineSpan, NineShown, NineAlpha, NineFile
Nova.NineTint = NineTint
Nova.NewThree, Nova.ThreeSpan, Nova.ThreeShown, Nova.ThreeColor, Nova.ThreeTint = NewThree, ThreeSpan, ThreeShown, ThreeColor, ThreeTint
Nova.TEX = TEX

-- A 1px rule that fades out towards both ends.
local function NewHairline(parent, layer)
    local h = {}
    h.a = parent:CreateTexture(nil, layer)
    h.a:SetTexture(WHITE)
    h.a:SetHeight(1)
    h.b = parent:CreateTexture(nil, layer)
    h.b:SetTexture(WHITE)
    h.b:SetHeight(1)
    EDM_SG(h.a, "HORIZONTAL", 1, 1, 1, 0, 1, 1, 1, 0.10)
    EDM_SG(h.b, "HORIZONTAL", 1, 1, 1, 0.10, 1, 1, 1, 0)
    return h
end

local function HairlineAt(h, frame, edge, inset)
    -- edge is "TOP" or "BOTTOM" of `frame`
    h.a:ClearAllPoints()
    h.a:SetPoint(edge .. "LEFT", frame, edge .. "LEFT", inset, 0)
    h.a:SetPoint(edge .. "RIGHT", frame, edge, 0, 0)
    h.b:ClearAllPoints()
    h.b:SetPoint(edge .. "LEFT", frame, edge, 0, 0)
    h.b:SetPoint(edge .. "RIGHT", frame, edge .. "RIGHT", -inset, 0)
end

local function HairlineShown(h, shown)
    h.a:SetShown(shown)
    h.b:SetShown(shown)
end

local function HairlineColor(h, r, g, b, a)
    EDM_SG(h.a, "HORIZONTAL", r, g, b, 0, r, g, b, a)
    EDM_SG(h.b, "HORIZONTAL", r, g, b, a, r, g, b, 0)
end

-- Texcoords that mirror a top-left corner texture into the other corners.
local CORNER_COORDS = {
    TOPLEFT     = { 0, 1, 0, 1 },
    TOPRIGHT    = { 1, 0, 0, 1 },
    BOTTOMLEFT  = { 0, 1, 1, 0 },
    BOTTOMRIGHT = { 1, 0, 1, 0 },
}

local function Corner(frame, file, point, size, layer, sublevel, dx, dy)
    local t = frame:CreateTexture(nil, layer, nil, sublevel)
    t:SetTexture(file)
    t:SetSize(size, size)
    t:SetPoint(point, frame, point, dx or 0, dy or 0)
    local c = CORNER_COORDS[point]
    t:SetTexCoord(c[1], c[2], c[3], c[4])
    return t
end

local function ShowAll(list, shown)
    for _, t in ipairs(list) do t:SetShown(shown) end
end

-- ── Glass ───────────────────────────────────────────────────────────────────
-- Shadow, rounded fill and hairline ring, all as textures on `f` itself at
-- the bottom of its BACKGROUND layer, so everything the frame and its
-- children draw sits on top. Used by the meter window and by every popup.

local function BuildGlass(f)
    local n = {}

    -- Soft shadow: four corner pieces and four edges around the frame,
    -- reaching SHADOW px out. Drawn first so the glass sits on top.
    local P = SHADOW + RADIUS
    local sc, sv, sh = TEX .. "nova_shadow_c", TEX .. "nova_shadow_v", TEX .. "nova_shadow_h"
    local tl = Corner(f, sc, "TOPLEFT",     P, "BACKGROUND", -8, -SHADOW,  SHADOW)
    local tr = Corner(f, sc, "TOPRIGHT",    P, "BACKGROUND", -8,  SHADOW,  SHADOW)
    local bl = Corner(f, sc, "BOTTOMLEFT",  P, "BACKGROUND", -8, -SHADOW, -SHADOW)
    local br = Corner(f, sc, "BOTTOMRIGHT", P, "BACKGROUND", -8,  SHADOW, -SHADOW)
    local function edge(file)
        local t = f:CreateTexture(nil, "BACKGROUND", nil, -8)
        t:SetTexture(file)
        return t
    end
    local top = edge(sv)
    top:SetPoint("TOPLEFT", tl, "TOPRIGHT")
    top:SetPoint("BOTTOMRIGHT", tr, "BOTTOMLEFT")
    local bottom = edge(sv)
    bottom:SetPoint("TOPLEFT", bl, "TOPRIGHT")
    bottom:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT")
    bottom:SetTexCoord(0, 1, 1, 0)
    local left = edge(sh)
    left:SetPoint("TOPLEFT", tl, "BOTTOMLEFT")
    left:SetPoint("BOTTOMRIGHT", bl, "TOPRIGHT")
    local right = edge(sh)
    right:SetPoint("TOPLEFT", tr, "BOTTOMLEFT")
    right:SetPoint("BOTTOMRIGHT", br, "TOPRIGHT")
    right:SetTexCoord(1, 0, 0, 1)
    n.shadow = { tl, tr, bl, br, top, bottom, left, right }

    -- Glass fill: rounded corners plus three bands between them.
    n.fTL = Corner(f, CORNER, "TOPLEFT",     RADIUS, "BACKGROUND", -6)
    n.fTR = Corner(f, CORNER, "TOPRIGHT",    RADIUS, "BACKGROUND", -6)
    n.fBL = Corner(f, CORNER, "BOTTOMLEFT",  RADIUS, "BACKGROUND", -6)
    n.fBR = Corner(f, CORNER, "BOTTOMRIGHT", RADIUS, "BACKGROUND", -6)
    local function band()
        local t = f:CreateTexture(nil, "BACKGROUND", nil, -6)
        t:SetTexture(WHITE)
        return t
    end
    n.fTop = band()
    n.fTop:SetPoint("TOPLEFT", n.fTL, "TOPRIGHT")
    n.fTop:SetPoint("BOTTOMRIGHT", n.fTR, "BOTTOMLEFT")
    n.fBot = band()
    n.fBot:SetPoint("TOPLEFT", n.fBL, "TOPRIGHT")
    n.fBot:SetPoint("BOTTOMRIGHT", n.fBR, "BOTTOMLEFT")
    n.fMid = band()
    n.fMid:SetPoint("TOPLEFT", n.fTL, "BOTTOMLEFT")
    n.fMid:SetPoint("BOTTOMRIGHT", n.fBR, "TOPRIGHT")
    n.fill = { n.fTL, n.fTR, n.fBL, n.fBR, n.fTop, n.fBot, n.fMid }

    -- Hairline border following the same curve, brighter along the top like
    -- light catching the edge of a pane of glass.
    n.rTL = Corner(f, RING, "TOPLEFT",     RADIUS, "BACKGROUND", -5)
    n.rTR = Corner(f, RING, "TOPRIGHT",    RADIUS, "BACKGROUND", -5)
    n.rBL = Corner(f, RING, "BOTTOMLEFT",  RADIUS, "BACKGROUND", -5)
    n.rBR = Corner(f, RING, "BOTTOMRIGHT", RADIUS, "BACKGROUND", -5)
    local function line()
        local t = f:CreateTexture(nil, "BACKGROUND", nil, -5)
        t:SetTexture(WHITE)
        return t
    end
    n.rTop = line()
    n.rTop:SetPoint("TOPLEFT", n.rTL, "TOPRIGHT")
    n.rTop:SetPoint("TOPRIGHT", n.rTR, "TOPLEFT")
    n.rTop:SetHeight(1)
    n.rBot = line()
    n.rBot:SetPoint("BOTTOMLEFT", n.rBL, "BOTTOMRIGHT")
    n.rBot:SetPoint("BOTTOMRIGHT", n.rBR, "BOTTOMLEFT")
    n.rBot:SetHeight(1)
    n.rLeft = line()
    n.rLeft:SetPoint("TOPLEFT", n.rTL, "BOTTOMLEFT")
    n.rLeft:SetPoint("BOTTOMLEFT", n.rBL, "TOPLEFT")
    n.rLeft:SetWidth(1)
    n.rRight = line()
    n.rRight:SetPoint("TOPRIGHT", n.rTR, "BOTTOMRIGHT")
    n.rRight:SetPoint("BOTTOMRIGHT", n.rBR, "TOPRIGHT")
    n.rRight:SetWidth(1)
    n.ring = { n.rTL, n.rTR, n.rBL, n.rBR, n.rTop, n.rBot, n.rLeft, n.rRight }
    return n
end

-- Colour the glass: `c` is the fill colour (the top is derived lighter, so
-- the pane reads as lit from above), `bc` the edge colour.
local function PaintGlass(n, c, bc, showFill, showRing)
    local a = c.a or 0.93
    local tr_, tg_, tb_ = math.min(1, c.r * 1.45 + 0.012), math.min(1, c.g * 1.45 + 0.012), math.min(1, c.b * 1.45 + 0.016)
    for _, t in ipairs({ n.fTL, n.fTR, n.fTop }) do t:SetVertexColor(tr_, tg_, tb_, a) end
    for _, t in ipairs({ n.fBL, n.fBR, n.fBot }) do t:SetVertexColor(c.r, c.g, c.b, a) end
    EDM_SG(n.fMid, "VERTICAL", c.r, c.g, c.b, a, tr_, tg_, tb_, a)
    ShowAll(n.fill, showFill)
    -- A shadow under a see-through pane would show as a dark rim.
    ShowAll(n.shadow, showFill and a >= 0.5)
    for _, t in ipairs(n.shadow) do t:SetVertexColor(0, 0, 0, 0.55) end

    local ba = bc.a or 0.09
    local hi = math.min(1, ba * 1.8)
    for _, t in ipairs({ n.rTL, n.rTR, n.rTop }) do t:SetVertexColor(bc.r, bc.g, bc.b, hi) end
    for _, t in ipairs({ n.rBL, n.rBR, n.rBot }) do t:SetVertexColor(bc.r, bc.g, bc.b, ba) end
    EDM_SG(n.rLeft,  "VERTICAL", bc.r, bc.g, bc.b, ba, bc.r, bc.g, bc.b, hi)
    EDM_SG(n.rRight, "VERTICAL", bc.r, bc.g, bc.b, ba, bc.r, bc.g, bc.b, hi)
    ShowAll(n.ring, showRing)
end

local function HideGlass(n)
    ShowAll(n.shadow, false)
    ShowAll(n.fill, false)
    ShowAll(n.ring, false)
end

-- ── Window ──────────────────────────────────────────────────────────────────

local function BuildWindow(inst)
    local n = BuildGlass(inst.frame)

    -- Title bar: a fading rule instead of the filled strip.
    local tb = inst.titleBar
    if tb then
        n.titleRule = NewHairline(tb, "ARTWORK")
        HairlineAt(n.titleRule, tb, "BOTTOM", 10)
    end

    -- Toolbar: a recessed track with the mode as a coloured chip on it.
    local bar = inst.toolbar
    if bar then
        n.track = NewPill(bar, "BACKGROUND", 1)
        n.chip  = NewPill(bar, "BORDER", 1)
        n.enemyHover = NewPill(bar, "BORDER", 1)
        n.segHover   = NewPill(bar, "BORDER", 1)
    end

    -- Footer: the same fading rule along its top edge.
    if inst.statusBar then
        n.footRule = NewHairline(inst.statusBar, "ARTWORK")
        HairlineAt(n.footRule, inst.statusBar, "TOP", 10)
    end

    -- Kit artwork for the same parts (shown only under the Epic skin). The
    -- window panel sits where the glass fill does; the strips go on their
    -- own frames, which draw above the window's textures.
    n.kWin = NewNine(inst.frame, "kit_window", "BACKGROUND", -6)
    if tb then n.kTitle = NewThree(tb, "kit_titlebar", "BACKGROUND", 1) end
    if inst.statusBar then n.kFoot = NewThree(inst.statusBar, "kit_footer", "BACKGROUND", 1) end
    -- Toolbar: three chips as in the design. The mode chip is the selected
    -- card artwork (lit edge, tinted with the mode colour); team and segment
    -- are the plain card artwork.
    if bar then
        if inst.modeBtn then n.kMode = NewChip(inst.modeBtn, "kit_card_sel") end
        if inst.enemyBtn then n.kEnemy = NewChip(inst.enemyBtn, "kit_card") end
        if inst.segmentBtn then n.kSeg = NewChip(inst.segmentBtn, "kit_card") end
    end

    inst._nova = n
    return n
end

-- Title buttons under the kit: a framed square behind each icon. The
-- resting artwork would vanish on the equally dark title strip, so the
-- lighter states are used one step up: hover artwork at rest, pressed
-- artwork under the mouse, pressed and dimmed while held. The icon rests
-- white, as in the design, and takes its colour on hover.
local function KitButtonFace(b, state)
    if not b.bg then return end
    b.bg:SetTexture(TEX .. (state == "normal" and "kit_btn_hover" or "kit_btn_down"))
    local v = (state == "down") and 0.75 or 1
    b.bg:SetVertexColor(v, v, v, 1)
    if b.icon then
        if b.icon.SetDesaturated then b.icon:SetDesaturated(false) end
        if state == "normal" then
            b.icon:SetVertexColor(0.88, 0.91, 0.96, 1)
        else
            -- One hover colour for the row, the logo's gold, instead of six
            -- different ones; only close keeps its red as a warning.
            local c = b._hoverColor
            if c and c[1] >= 0.99 and c[2] <= 0.45 and c[3] <= 0.45 then
                b.icon:SetVertexColor(c[1], c[2], c[3], 1)
            else
                local gold = EDM.Constants.BRAND.gold
                b.icon:SetVertexColor(gold.r, gold.g, gold.b, 1)
            end
        end
    end
end

-- Hooks installed once per window. Each checks IsActive itself, so they cost
-- nothing and change nothing while another skin is in use.
local function HookWindow(inst)
    local n = inst._nova

    -- Title buttons: a soft round glow on hover instead of a box + underline.
    if inst.titleBar and inst.titleBar.buttons then
        for _, btn in ipairs(inst.titleBar.buttons) do
            btn:HookScript("OnEnter", function(b)
                if not Nova:IsActive() then return end
                if Nova:KitOn() then
                    KitButtonFace(b, "hover")
                else
                    local c = b._hoverColor or { 1, 1, 1 }
                    b.bg:SetTexture(DISC)
                    b.bg:SetVertexColor(c[1], c[2], c[3], 0.18)
                end
                if b.underline then b.underline:SetAlpha(0) end
                if b.icon and b.icon.SetDesaturated then b.icon:SetDesaturated(false) end
            end)
            btn:HookScript("OnLeave", function(b)
                if Nova:IsActive() and b.icon and b.icon.SetDesaturated then b.icon:SetDesaturated(true) end
                if Nova:KitOn() then KitButtonFace(b, "normal") end
            end)
            btn:HookScript("OnMouseDown", function(b)
                if Nova:KitOn() then KitButtonFace(b, "down") end
            end)
            btn:HookScript("OnMouseUp", function(b)
                if Nova:KitOn() then KitButtonFace(b, b:IsMouseOver() and "hover" or "normal") end
            end)
        end
    end

    -- The mode chip carries the mode's colour; its own hover handlers reset
    -- the label to fixed blues, so the colour is put back after them.
    if inst.modeBtn then
        inst.modeBtn:HookScript("OnEnter", function() Nova:PaintChip(inst, true) end)
        inst.modeBtn:HookScript("OnLeave", function() Nova:PaintChip(inst, false) end)
    end
    -- Under the kit the chip comes up fully and the label brightens on
    -- hover; the button's own handlers recolour the label first.
    local function chipHover(btn, chip, pill, hover)
        if Nova:KitOn() and chip then
            NineAlpha(chip.nine, hover and 1 or 0.8)
            if btn.text and not (btn == inst.enemyBtn and inst.showEnemies) then
                local v = hover and 1 or 0.86
                btn.text:SetTextColor(v, v, v, 1)
            end
        elseif hover and Nova:IsActive() then
            PillShown(pill, true)
        else
            PillShown(pill, false)
        end
    end
    if inst.enemyBtn and n.enemyHover then
        inst.enemyBtn:HookScript("OnEnter", function(b) chipHover(b, n.kEnemy, n.enemyHover, true) end)
        inst.enemyBtn:HookScript("OnLeave", function(b) chipHover(b, n.kEnemy, n.enemyHover, false) end)
    end
    if inst.segmentBtn and n.segHover then
        inst.segmentBtn:HookScript("OnEnter", function(b) chipHover(b, n.kSeg, n.segHover, true) end)
        inst.segmentBtn:HookScript("OnLeave", function(b) chipHover(b, n.kSeg, n.segHover, false) end)
    end

    -- The mode button sizes itself to its label; under the kit the icon
    -- and the chevron need room on either side of it.
    if inst.ResizeModeBtn then
        local origResize = inst.ResizeModeBtn
        inst.ResizeModeBtn = function(self, ...)
            origResize(self, ...)
            if Nova:KitOn() and self.modeBtn and self.modeBtn.text then
                local w = (self.modeBtn.text:GetStringWidth() or 60) + 34
                self.modeBtn:SetWidth(math.max(70, math.min(240, w)))
            end
        end
    end

    -- Keep the chip in step with mode changes. UpdateTitleAccent runs on
    -- every mode switch; wrapping it on the window covers all of them.
    local orig = inst.UpdateTitleAccent
    inst.UpdateTitleAccent = function(self, ...)
        if orig then orig(self, ...) end
        Nova:PaintChip(self, false)
    end

    -- The window's two menus are built on first use, so they are glassed
    -- right after they open. The bar right-click goes through the same
    -- method, so it is covered too.
    local origMode = inst.ShowModeMenu
    inst.ShowModeMenu = function(self, ...)
        origMode(self, ...)
        Nova:Glass(self.customMenu)
        Nova:KitMenu(self, self.customMenu, "mode")
    end
    local origSeg = inst.ShowSegmentMenu
    inst.ShowSegmentMenu = function(self, ...)
        origSeg(self, ...)
        Nova:Glass(self.segmentMenu)
        Nova:KitMenu(self, self.segmentMenu, "seg")
    end

    -- The scroll indicator follows every relayout and every scroll; the
    -- legend strip follows every rebuild of the legend.
    local origLayout = inst.LayoutBars
    if origLayout then
        inst.LayoutBars = function(self, ...)
            origLayout(self, ...)
            Nova:KitScroll(self)
        end
    end
    local origHeader = inst.UpdateColumnHeader
    if origHeader then
        inst.UpdateColumnHeader = function(self, ...)
            origHeader(self, ...)
            Nova:KitHeader(self)
        end
    end
    -- The chip icons follow the segment and the team / enemy view.
    local origSetSeg = inst.SetSegment
    if origSetSeg then
        inst.SetSegment = function(self, ...)
            origSetSeg(self, ...)
            Nova:KitChipIcons(self)
        end
    end
    local origToggleEnemy = inst.ToggleEnemyView
    if origToggleEnemy then
        inst.ToggleEnemyView = function(self, ...)
            origToggleEnemy(self, ...)
            Nova:KitChipIcons(self)
        end
    end
end

-- The icons of the team / enemy chip and the segment chip follow what they
-- show: the group or the enemy skull; overall, current fight, a boss, trash,
-- a dungeon, a raid, an arena or a battleground.
local function SegmentIconFile(inst)
    local idx = inst.segmentIndex
    if idx == -1 then return TEX .. "icon_seg_overall" end
    if not idx or idx == 0 then return TEX .. "icon_seg_current" end
    local DB = EDM.Database
    local seg = DB and DB.Data and DB.Data.segments and DB.Data.segments[idx]
    if not seg then return TEX .. "icon_seg_current" end
    local ST = EDM.Constants.SEGMENT_TYPE
    if seg.bossName or seg.type == ST.BOSS then return TEX .. "icon_seg_boss" end
    if seg.instanceType == "arena" then return TEX .. "icon_place_arena" end
    if seg.instanceType == "pvp" then return TEX .. "icon_place_bg" end
    if seg.type == ST.TRASH then return TEX .. "icon_seg_trash" end
    if seg.instanceType == "party" then return TEX .. "icon_place_dungeon" end
    if seg.instanceType == "raid" then return TEX .. "icon_place_raid" end
    return TEX .. "icon_seg_current"
end

function Nova:KitChipIcons(inst)
    local n = inst and inst._nova
    if not (n and self:KitOn()) then return end
    if n.kEnemy then
        n.kEnemy.icon:SetTexture(inst.showEnemies and (TEX .. "icon_enemy") or (TEX .. "nav_profiles"))
    end
    if n.kSeg then n.kSeg.icon:SetTexture(SegmentIconFile(inst)) end
end

function Nova:PaintChip(inst, hover)
    local n = inst and inst._nova
    if not (n and n.chip) or not self:IsActive() then return end
    local r, g, b = 0.45, 0.58, 1.0
    if inst.ModeAccentColor then r, g, b = inst:ModeAccentColor() end
    if self:KitOn() and n.kMode then
        -- The selected-card artwork in the mode's colour (its lit edge is
        -- what carries it), the mode icon in the same colour, the label
        -- white. Lifted towards white so a dark mode colour still reads.
        local lr, lg, lb = r * 0.7 + 0.3, g * 0.7 + 0.3, b * 0.7 + 0.3
        NineTint(n.kMode.nine, lr, lg, lb, hover and 1 or 0.9)
        n.kMode.icon:SetTexture(MODE_FILE[inst.mode] or (TEX .. "mode_damage"))
        n.kMode.icon:SetVertexColor(lr, lg, lb, 1)
        n.kMode.chev:SetVertexColor(0.85, 0.88, 0.94, 1)
        if inst.modeBtn and inst.modeBtn.text then
            local v = hover and 1 or 0.94
            inst.modeBtn.text:SetTextColor(v, v, v, 1)
        end
        return
    else
        PillColor(n.chip, r, g, b, hover and 0.32 or 0.20)
    end
    if inst.modeBtn and inst.modeBtn.text then
        inst.modeBtn.text:SetTextColor(r * 0.45 + 0.55, g * 0.45 + 0.55, b * 0.45 + 0.55, 1)
    end
end

function Nova:StyleWindow(inst)
    if not (inst and inst.frame) then return end
    -- Leaving the kit: the toolbar goes back to its built height before
    -- anything below measures it.
    if inst.toolbar and inst.toolbar._kitTall and not self:KitOn() then
        inst.toolbar._kitTall = nil
        inst.toolbar:SetHeight(18)
    end
    local on = self:IsActive()
    local n = inst._nova
    if not n then
        if not on then return end
        n = BuildWindow(inst)
        HookWindow(inst)
    end

    local f       = inst.frame
    local profile = (EDM.db and EDM.db.profile) or {}
    local wdb     = profile.window or {}
    local barH    = (profile.bars and profile.bars.height) or 20
    local tb, tool, foot = inst.titleBar, inst.toolbar, inst.statusBar

    if on then
        -- The backdrop stays (other code keeps setting it) but goes clear.
        if f.SetBackdropColor then f:SetBackdropColor(0, 0, 0, 0) end
        if f.SetBackdropBorderColor then f:SetBackdropBorderColor(0, 0, 0, 0) end

        PaintGlass(n,
            wdb.backgroundColor or { r = 0.055, g = 0.060, b = 0.080, a = 0.93 },
            wdb.borderColor or { r = 1, g = 1, b = 1, a = 0.09 },
            wdb.showBackground ~= false, wdb.showBorder ~= false)

        local ar, ag, ab = self:Accent()
        if tb then
            if tb.bg then tb.bg:Hide() end
            if tb.border then tb.border:Hide() end
            if tb.topAccent then tb.topAccent:Hide() end
            if tb.accentGlow then tb.accentGlow:Hide() end
            HairlineColor(n.titleRule, ar * 0.5 + 0.5, ag * 0.5 + 0.5, ab * 0.5 + 0.5, 0.16)
            HairlineShown(n.titleRule, true)
            -- Icons rest in grey and take their colour on hover (see HookWindow):
            -- six differently coloured icons side by side read as noise.
            for _, btn in ipairs(tb.buttons or {}) do
                if btn.underline then btn.underline:SetAlpha(0) end
                if btn.icon and btn.icon.SetDesaturated then btn.icon:SetDesaturated(true) end
            end
        end

        if tool then
            if tool.bg then tool.bg:Hide() end
            if tool.sep then tool.sep:Hide() end
            local th = math.max(14, (tool:GetHeight() or 18))
            PillSpan(n.track, tool, 6, -6, th)
            PillColor(n.track, 1, 1, 1, 0.045)
            PillShown(n.track, true)
            if inst.modeBtn then
                inst.modeBtn:ClearAllPoints()
                inst.modeBtn:SetPoint("LEFT", tool, "LEFT", 10, 0)
                if inst.modeBtn.bg then inst.modeBtn.bg:SetAlpha(0) end
                if inst.modeBtn.accent then inst.modeBtn.accent:Hide() end
                PillSpan(n.chip, inst.modeBtn, -2, 2, th - 4)
                PillShown(n.chip, true)
                self:PaintChip(inst, false)
            end
            if inst.enemyBtn then
                if inst.enemyBtn.bg then inst.enemyBtn.bg:SetAlpha(0) end
                PillSpan(n.enemyHover, inst.enemyBtn, -2, 2, th - 4)
                PillColor(n.enemyHover, 1, 1, 1, 0.07)
                PillShown(n.enemyHover, false)
            end
            if inst.segmentBtn then
                if inst.segmentBtn.bg then inst.segmentBtn.bg:SetAlpha(0) end
                PillSpan(n.segHover, inst.segmentBtn, -3, 0, th - 4)
                PillColor(n.segHover, 1, 1, 1, 0.07)
                PillShown(n.segHover, false)
            end
        end

        if foot then
            if foot.bg then foot.bg:Hide() end
            if foot.border then foot.border:Hide() end
            if foot.bottomAccent then foot.bottomAccent:Hide() end
            HairlineColor(n.footRule, ar * 0.5 + 0.5, ag * 0.5 + 0.5, ab * 0.5 + 0.5, 0.12)
            HairlineShown(n.footRule, true)
        end

        -- Inset the bar area so pills never touch the rounded edge. The
        -- column header's right edge is pulled in further by the width of a
        -- pill's end cap, because the bars' last column is (see StyleBar):
        -- that keeps every label over its column.
        if inst.columnHeader and tool then
            local capIn = barH / 2 + 1
            inst.columnHeader:ClearAllPoints()
            inst.columnHeader:SetPoint("TOPLEFT", tool, "BOTTOMLEFT", PAD, -3)
            inst.columnHeader:SetPoint("TOPRIGHT", tool, "BOTTOMRIGHT", -(PAD + capIn - 5), -3)
        end
        if inst.content and inst.columnHeader then
            inst.content:ClearAllPoints()
            inst.content:SetPoint("TOPLEFT", inst.columnHeader, "BOTTOMLEFT", 0, -2)
            inst.content:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 18)
        end
        if inst.resizeHandle then
            inst.resizeHandle:ClearAllPoints()
            inst.resizeHandle:SetPoint("BOTTOMRIGHT", -3, 3)
        end
    else
        HideGlass(n)
        if tb then
            if tb.bg then tb.bg:Show() end
            if tb.border then tb.border:Show() end
            HairlineShown(n.titleRule, false)
            for _, btn in ipairs(tb.buttons or {}) do
                if btn.underline then btn.underline:SetAlpha(1) end
                if btn.icon and btn.icon.SetDesaturated then btn.icon:SetDesaturated(false) end
            end
        end
        if tool then
            if tool.bg then tool.bg:Show() end
            if tool.sep then tool.sep:Show() end
            PillShown(n.track, false)
            PillShown(n.chip, false)
            PillShown(n.enemyHover, false)
            PillShown(n.segHover, false)
            if inst.modeBtn then
                inst.modeBtn:ClearAllPoints()
                inst.modeBtn:SetPoint("LEFT", tool, "LEFT", 6, 0)
                if inst.modeBtn.bg then inst.modeBtn.bg:SetAlpha(1) end
                if inst.modeBtn.accent then inst.modeBtn.accent:Show() end
                if inst.modeBtn.text then inst.modeBtn.text:SetTextColor(0.45, 0.72, 1, 1) end
            end
            if inst.enemyBtn and inst.enemyBtn.bg then inst.enemyBtn.bg:SetAlpha(1) end
            if inst.segmentBtn and inst.segmentBtn.bg then inst.segmentBtn.bg:SetAlpha(1) end
        end
        if foot then
            if foot.bg then foot.bg:Show() end
            if foot.border then foot.border:Show() end
            if foot.bottomAccent then foot.bottomAccent:Show() end
            HairlineShown(n.footRule, false)
        end
        -- The anchors CreateContentArea / CreateResizeHandle set.
        if inst.columnHeader and tool then
            inst.columnHeader:ClearAllPoints()
            inst.columnHeader:SetPoint("TOPLEFT", tool, "BOTTOMLEFT", 1, -1)
            inst.columnHeader:SetPoint("TOPRIGHT", tool, "BOTTOMRIGHT", -1, -1)
        end
        if inst.content and inst.columnHeader then
            inst.content:ClearAllPoints()
            inst.content:SetPoint("TOPLEFT", inst.columnHeader, "BOTTOMLEFT", 0, -1)
            inst.content:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 16)
        end
        if inst.resizeHandle then
            inst.resizeHandle:ClearAllPoints()
            inst.resizeHandle:SetPoint("BOTTOMRIGHT", -1, 1)
        end
    end
    self:KitWindow(inst)
end

-- Swap the window between Nova's tinted shapes and the kit artwork. Runs
-- after StyleWindow has laid out Nova, so the kit only changes what is drawn,
-- never where things sit.
function Nova:KitWindow(inst)
    local n = inst and inst._nova
    if not (n and n.kWin) then return end
    local kit = self:KitOn()
    local tb, tool, foot = inst.titleBar, inst.toolbar, inst.statusBar

    if not kit then
        NineShown(n.kWin, false)
        if n.kTitle then ThreeShown(n.kTitle, false) end
        if n.kFoot then ThreeShown(n.kFoot, false) end
        -- Chips off, labels back where the toolbar builder put them.
        for _, c in ipairs({ n.kMode, n.kEnemy, n.kSeg }) do ChipShown(c, false) end
        if tool and tool._kitChips then
            tool._kitChips = nil
            -- chip labels back to the font the toolbar builder gave them
            for _, b in ipairs({ inst.modeBtn, inst.enemyBtn, inst.segmentBtn }) do
                local o = b and b._kitFontOrig
                if o and o[1] then pcall(b.text.SetFont, b.text, o[1], o[2] or 9, o[3] or "OUTLINE") end
            end
            -- sizes and anchors as in MainFrame's CreateToolbar
            if inst.modeBtn then
                inst.modeBtn:SetHeight(16)
                if inst.modeBtn.text then
                    inst.modeBtn.text:ClearAllPoints()
                    inst.modeBtn.text:SetPoint("LEFT", 4, 0)
                end
            end
            if inst.enemyBtn then
                inst.enemyBtn:SetSize(42, 16)
                if inst.enemyBtn.text then
                    inst.enemyBtn.text:ClearAllPoints()
                    inst.enemyBtn.text:SetPoint("CENTER", 0, 0)
                end
            end
            if inst.segmentBtn then
                inst.segmentBtn:SetHeight(16)
                if inst.segmentBtn.text then
                    inst.segmentBtn.text:ClearAllPoints()
                    inst.segmentBtn.text:SetPoint("LEFT", 4, 0)
                    inst.segmentBtn.text:SetPoint("RIGHT", 0, 0)
                end
            end
            if inst.ResizeModeBtn then inst:ResizeModeBtn() end
        end
        for _, btn in ipairs((tb and tb.buttons) or {}) do
            if btn.bg and btn._kitFace then
                btn._kitFace = nil
                btn.bg:ClearAllPoints()
                btn.bg:SetPoint("TOPLEFT", 2, -2)
                btn.bg:SetPoint("BOTTOMRIGHT", -2, 2)
                btn.bg:SetColorTexture(1, 1, 1, 0)
            end
        end
        self:KitExtras(inst, false)
        return
    end

    local wdb = (EDM.db and EDM.db.profile and EDM.db.profile.window) or {}
    local bgc = wdb.backgroundColor or {}
    local showBg = wdb.showBackground ~= false

    -- The panel replaces Nova's fill and hairline ring; the shadow stays.
    ShowAll(n.fill, false)
    ShowAll(n.ring, false)
    ShowAll(n.shadow, showBg)
    NineSpan(n.kWin, inst.frame, 16)
    NineAlpha(n.kWin, bgc.a or 0.95)
    NineShown(n.kWin, showBg)

    if tb and n.kTitle then
        HairlineShown(n.titleRule, false)
        ThreeSpan(n.kTitle, tb, 0, 0, tb:GetHeight() or 24, "TOP")
        ThreeColor(n.kTitle, 1, 1, 1, showBg and 1 or 0)
        ThreeShown(n.kTitle, true)
        for _, btn in ipairs(tb.buttons or {}) do
            if btn.bg then
                -- square, so the rounded corners of the artwork stay round;
                -- the title buttons are 22 x 20 (MainFrame CreateTitleButton)
                local s = 18
                btn.bg:ClearAllPoints()
                btn.bg:SetPoint("CENTER", btn, "CENTER", 0, 0)
                btn.bg:SetSize(s, s)
                btn._kitFace = true
                KitButtonFace(btn, btn:IsMouseOver() and "hover" or "normal")
            end
        end
    end

    if foot and n.kFoot then
        HairlineShown(n.footRule, false)
        ThreeSpan(n.kFoot, foot, 0, 0, math.max(14, foot:GetHeight() or 16), "BOTTOM")
        ThreeColor(n.kFoot, 1, 1, 1, showBg and 1 or 0)
        ThreeShown(n.kFoot, true)
    end

    if tool then
        -- Three chips as in the design, on a toolbar a little taller than
        -- the flat one so the chips have room for their edge.
        PillShown(n.track, false)
        PillShown(n.chip, false)
        PillShown(n.enemyHover, false)
        PillShown(n.segHover, false)
        if not tool._kitTall then
            tool._kitTall = true
            tool:SetHeight(24)
        end
        tool._kitChips = true
        local modeBtn, enemyBtn, segBtn = inst.modeBtn, inst.enemyBtn, inst.segmentBtn

        -- The chip labels follow the bar font ("Font Face" / "Font Style").
        -- The toolbar builder gives them a fixed 9 pt fallback font, which
        -- in the old flat strip went unnoticed; as chips right above the
        -- rows a font change that skipped them read as "fonts do not change".
        local bdb = (EDM.db and EDM.db.profile and EDM.db.profile.bars) or {}
        local LSMlib = LibStub and LibStub("LibSharedMedia-3.0", true)
        local face = LSMlib and bdb.font and LSMlib:Fetch("font", bdb.font, true)
        local size = math.max(9, math.min(13, (bdb.fontSize or 11) - 2))
        local flags = bdb.fontFlags or "OUTLINE"
        if flags == "NONE" then flags = "" end
        for _, b in ipairs({ modeBtn, enemyBtn, segBtn }) do
            if b and b.text and face then
                if not b._kitFontOrig then b._kitFontOrig = { b.text:GetFont() } end
                local ok = pcall(b.text.SetFont, b.text, face, size, flags)
                if not ok or not b.text:GetFont() then
                    pcall(b.text.SetFont, b.text, b._kitFontOrig[1], size, flags)
                end
            end
        end
        if modeBtn and n.kMode then
            modeBtn:SetHeight(18)
            if modeBtn.text then
                modeBtn.text:ClearAllPoints()
                modeBtn.text:SetPoint("LEFT", 17, 0)
            end
            if inst.ResizeModeBtn then inst:ResizeModeBtn() end
            ChipLayout(n.kMode, modeBtn, MODE_FILE[inst.mode])
            ChipShown(n.kMode, true)
            self:PaintChip(inst, modeBtn:IsMouseOver())
        end
        if enemyBtn and n.kEnemy then
            enemyBtn:SetSize(66, 18)
            if enemyBtn.text then
                enemyBtn.text:ClearAllPoints()
                enemyBtn.text:SetPoint("LEFT", 17, 0)
                -- the enemy view keeps its red label, as without the kit
                if inst.showEnemies then
                    enemyBtn.text:SetTextColor(1.0, 0.45, 0.45, 1)
                else
                    enemyBtn.text:SetTextColor(0.86, 0.86, 0.86, 1)
                end
            end
            ChipLayout(n.kEnemy, enemyBtn, inst.showEnemies and (TEX .. "icon_enemy") or (TEX .. "nav_profiles"))
            n.kEnemy.icon:SetVertexColor(0.80, 0.84, 0.92, 1)
            n.kEnemy.chev:SetVertexColor(0.70, 0.74, 0.82, 1)
            NineAlpha(n.kEnemy.nine, 0.8)
            ChipShown(n.kEnemy, true)
        end
        if segBtn and n.kSeg then
            segBtn:SetHeight(18)
            if segBtn.text then
                segBtn.text:ClearAllPoints()
                segBtn.text:SetPoint("LEFT", 17, 0)
                segBtn.text:SetPoint("RIGHT", -12, 0)
                segBtn.text:SetTextColor(0.86, 0.86, 0.86, 1)
            end
            ChipLayout(n.kSeg, segBtn, SegmentIconFile(inst))
            n.kSeg.icon:SetVertexColor(0.80, 0.84, 0.92, 1)
            n.kSeg.chev:SetVertexColor(0.70, 0.74, 0.82, 1)
            NineAlpha(n.kSeg.nine, 0.8)
            ChipShown(n.kSeg, true)
        end
    end
    self:KitExtras(inst, true)
end

-- The smaller pieces of the meter window: the resize grip, the strip under
-- the column legend, the scroll indicator.
function Nova:KitExtras(inst, kit)
    local n = inst and inst._nova
    if not n then return end

    -- Resize grip: the artwork instead of six code-drawn dots.
    local rh = inst.resizeHandle
    if rh then
        if not n.gripDots then
            n.gripDots = {}
            for _, r in ipairs({ rh:GetRegions() }) do
                if r.GetObjectType and r:GetObjectType() == "Texture" then n.gripDots[#n.gripDots + 1] = r end
            end
            n.kGrip = rh:CreateTexture(nil, "OVERLAY")
            n.kGrip:SetTexture(TEX .. "kit_grip")
            n.kGrip:SetSize(12, 12)
            n.kGrip:SetPoint("BOTTOMRIGHT", -1, 1)
            n.kGrip:SetVertexColor(0.62, 0.67, 0.78, 0.85)
        end
        for _, d in ipairs(n.gripDots) do d:SetAlpha(kit and 0 or 1) end
        n.kGrip:SetShown(kit)
    end

    self:KitHeader(inst)
    self:KitScroll(inst)
end

-- The strip behind the "Player / Total / DPS / %" legend.
function Nova:KitHeader(inst)
    local n, h = inst and inst._nova, inst and inst.columnHeader
    if not (n and h) then return end
    if not n.kHdr then n.kHdr = NewThree(h, "kit_colheader", "BACKGROUND", 1) end
    if self:KitOn() then
        ThreeSpan(n.kHdr, h, 0, 0, math.max(8, h:GetHeight() or 13))
        ThreeColor(n.kHdr, 1, 1, 1, 0.9)
        ThreeShown(n.kHdr, true)
    else
        ThreeShown(n.kHdr, false)
    end
end

-- A scroll indicator for the row list (the list scrolls with the wheel and
-- showed nothing of it): a groove down the right edge and a thumb whose
-- size and place follow how much of the list is in view. Drawn only when
-- there is more list than window.
function Nova:KitScroll(inst)
    local n, c = inst and inst._nova, inst and inst.content
    if not (n and c) then return end
    if not n.sbTrack then
        n.sbTrack = NewThreeV(c, "kit_scroll_track", "ARTWORK", 3)
        n.sbThumb = NewThreeV(c, "kit_scroll_thumb", "ARTWORK", 4)
    end
    local total = inst.barCount or 0
    local visible = inst.GetVisibleBarCount and inst:GetVisibleBarCount() or total
    if not (self:KitOn() and total > visible and visible > 0) then
        ThreeVShown(n.sbTrack, false); ThreeVShown(n.sbThumb, false)
        return
    end
    local W, RIGHT, TOP, BOTTOM = 6, 1, 2, 2
    local trackH = (c:GetHeight() or 100) - TOP - BOTTOM
    local thumbH = math.max(2 * W, math.floor(trackH * visible / total))
    local maxOff = math.max(1, total - visible)
    local off = math.max(0, math.min(maxOff, inst.scrollOffset or 0))
    local y = TOP + math.floor((trackH - thumbH) * off / maxOff)

    ThreeVSpan(n.sbTrack, c, RIGHT, TOP, BOTTOM, W)
    ThreeVShown(n.sbTrack, true)
    local th = n.sbThumb
    th.t:ClearAllPoints(); th.t:SetSize(W, W)
    th.t:SetPoint("TOPRIGHT", c, "TOPRIGHT", -RIGHT, -y)
    th.b:ClearAllPoints(); th.b:SetSize(W, W)
    th.b:SetPoint("TOPRIGHT", c, "TOPRIGHT", -RIGHT, -(y + thumbH - W))
    ThreeVShown(th, true)
end

-- The two pickers (mode, segment): every entry a card -- the chosen one
-- with the lit edge -- and a soft gold wash under the mouse, as in the
-- design; the flat fills and violet stripes they were built with stay out.
local function StyleMenuEntry(btn, selected, kit, old)
    local k = btn._kit
    if not k then
        if not kit then return end
        k = {
            sel = NewThree(btn, "kit_navsel", "BACKGROUND", 2),
            hl  = NewThree(btn, "kit_menuhl", "HIGHLIGHT", 0),
        }
        btn._kit = k
        ThreeShown(k.hl, true)
    end
    for _, t in ipairs(old) do t:SetAlpha(kit and 0 or 1) end
    if kit then
        local h = btn:GetHeight() or 20
        ThreeSpan(k.sel, btn, 0, 0, h)
        ThreeShown(k.sel, selected and true or false)
        ThreeSpan(k.hl, btn, 0, 0, h)
        local g = EDM.Constants.BRAND.gold
        ThreeColor(k.hl, g.r, g.g, g.b, 0.55)
    else
        ThreeShown(k.sel, false)
        ThreeShown(k.hl, false)
    end
end

function Nova:KitMenu(inst, menu, kind)
    if not menu then return end
    local kit = self:KitOn()
    if kind == "mode" then
        for _, btn in ipairs(menu._items or {}) do
            local old = {}
            if btn.bg then old[#old + 1] = btn.bg end
            if btn.stripe then old[#old + 1] = btn.stripe end
            StyleMenuEntry(btn, inst.mode == btn.mode, kit, old)
        end
        -- The violet hairlines under the column headers: the brand's, here.
        local B = EDM.Constants.BRAND
        for _, line in ipairs(menu._hdrLines or {}) do
            if kit then
                EDM_SG(line, "HORIZONTAL", B.orange.r, B.orange.g, B.orange.b, 0.55, B.gold.r, B.gold.g, B.gold.b, 0.55)
            else
                EDM_SG(line, "HORIZONTAL", 0.60, 0.50, 1.0, 0.55, 0.48, 0.72, 1.0, 0.55)
            end
        end
    else
        for _, btn in ipairs(menu.buttons or {}) do
            if btn:IsShown() then
                local old = {}
                if btn.selected then old[#old + 1] = btn.selected end
                if btn.highlight then old[#old + 1] = btn.highlight end
                -- the menu rebuilds its buttons on every open, so what is
                -- "selected" is read from the flat marker before it is hidden
                StyleMenuEntry(btn, btn.selected and btn.selected:IsShown() and not (btn.sepLine and btn.sepLine:IsShown()), kit, old)
            end
        end
    end
end

-- ── Popups ──────────────────────────────────────────────────────────────────
-- Menus and tooltips keep choosing their own colours. Nova catches each
-- choice as it is made and paints it as glass instead of a flat rectangle,
-- so whatever colour a popup asks for, it still gets -- just rounded, lit
-- and shadowed. Leaving Nova hands the colours straight back.

-- The thin gradient strips some popups lay across their top edge at (1, -1).
-- Square, they would cut through the rounded corners.
local function TopAccents(f)
    local out = {}
    for _, r in ipairs({ f:GetRegions() }) do
        -- f.Center is the backdrop's own fill, inset by the same (1, -1).
        if r ~= f.Center and r.GetObjectType and r:GetObjectType() == "Texture" and r:GetNumPoints() >= 1 then
            local p, _, _, x, y = r:GetPoint(1)
            local h = r:GetHeight()
            if p == "TOPLEFT" and x == 1 and y == -1 and h and h <= 2 then
                out[#out + 1] = r
            end
        end
    end
    return out
end

local POPUP_EDGE = { r = 1, g = 1, b = 1, a = 0.10 }

-- Whether a glassed frame shows its glass. A frame can carry its own rule
-- (`_novaWhen`): the settings dialog follows its own theme switch rather
-- than the meter's frame switch.
function Nova:GlassOn(f)
    if f and f._novaWhen then
        local ok, on = pcall(f._novaWhen)
        return ok and on and true or false
    end
    return self:IsActive()
end

-- Which kit panel a glassed frame wears: "window" for the larger windows,
-- "tooltip" for the tooltips, the popup panel for everything else.
local KIT_PANEL = { window = { "kit_window", 16 }, tooltip = { "kit_tooltip", 12 }, popup = { "kit_popup", 12 } }

function Nova:PaintPopup(f)
    local g = f and f._novaGlass
    if not g then return end
    f._novaBusy = true
    -- A frame with its own rule (_novaWhen: the settings dialog and its
    -- menus) wears the kit only when it says so (_novaKit: not under the
    -- light settings theme, the artwork being dark); everything else wears
    -- the kit panel whenever the Epic skin is on.
    local kit = self:KitOn() and self:GlassOn(f)
    if kit and f._novaWhen then
        local ok, yes = pcall(f._novaKit or function() return false end)
        kit = ok and yes and true or false
    end
    if kit then
        if not g.kit then g.kit = NewNine(f, "kit_popup", "BACKGROUND", -6) end
        local spec = KIT_PANEL[f._novaKind or "popup"] or KIT_PANEL.popup
        NineFile(g.kit, spec[1])
        NineSpan(g.kit, f, spec[2])
        NineAlpha(g.kit, math.max(0.85, g.bg.a or 0.97))
        NineShown(g.kit, true)
        f:SetBackdropColor(0, 0, 0, 0)
        f:SetBackdropBorderColor(0, 0, 0, 0)
        ShowAll(g.fill, false)
        ShowAll(g.ring, false)
        ShowAll(g.shadow, true)
        for _, t in ipairs(g.shadow) do t:SetVertexColor(0, 0, 0, 0.55) end
        for _, t in ipairs(g.accents) do t:Hide() end
        f._novaBusy = false
        return
    end
    if g.kit then NineShown(g.kit, false) end
    if self:GlassOn(f) then
        f:SetBackdropColor(0, 0, 0, 0)
        f:SetBackdropBorderColor(0, 0, 0, 0)
        -- Popups pick opaque mid-grey borders; on glass the edge reads as a
        -- light hairline instead, carrying a hint of the skin's accent.
        local ar, ag, ab = self:Accent()
        POPUP_EDGE.r, POPUP_EDGE.g, POPUP_EDGE.b = ar * 0.35 + 0.65, ag * 0.35 + 0.65, ab * 0.35 + 0.65
        PaintGlass(g, g.bg, POPUP_EDGE, true, true)
        for _, t in ipairs(g.accents) do t:Hide() end
    else
        f:SetBackdropColor(g.bg.r, g.bg.g, g.bg.b, g.bg.a)
        f:SetBackdropBorderColor(g.edge.r, g.edge.g, g.edge.b, g.edge.a)
        HideGlass(g)
        for _, t in ipairs(g.accents) do t:Show() end
    end
    f._novaBusy = false
end

-- `extras`: further regions the glass replaces -- a window's square title
-- strip, its own makeshift shadow. Read once, before the glass is built,
-- so the glass's own textures are never mistaken for one of them.
function Nova:Glass(f, extras, kind)
    if not (f and f.SetBackdropColor and f.GetBackdropColor) then return end
    if kind then f._novaKind = kind end
    local g = f._novaGlass
    if not g then
        if not self:GlassOn(f) then return end
        local accents = TopAccents(f)
        for _, r in ipairs(extras or {}) do accents[#accents + 1] = r end
        g = BuildGlass(f)
        f._novaGlass = g
        local r, gr, b, a = f:GetBackdropColor()
        g.bg = { r = r or 0.06, g = gr or 0.065, b = b or 0.085, a = a or 0.97 }
        local er, eg, eb, ea = f:GetBackdropBorderColor()
        g.edge = { r = er or 0.3, g = eg or 0.3, b = eb or 0.4, a = ea or 1 }
        g.accents = accents
        hooksecurefunc(f, "SetBackdropColor", function(self, cr, cg, cb, ca)
            if self._novaBusy then return end
            g.bg = { r = cr or 0, g = cg or 0, b = cb or 0, a = ca or 1 }
            Nova:PaintPopup(self)
        end)
        hooksecurefunc(f, "SetBackdropBorderColor", function(self, cr, cg, cb, ca)
            if self._novaBusy then return end
            g.edge = { r = cr or 0, g = cg or 0, b = cb or 0, a = ca or 1 }
            Nova:PaintPopup(self)
        end)
        f:HookScript("OnShow", function(self) Nova:PaintPopup(self) end)
    end
    self:PaintPopup(f)
end

-- The larger windows. Each draws a square title strip across its top edge,
-- which on glass would sit over the rounded corners like a lid, so it goes
-- while Nova is active; the window's text, icons and buttons all stay.
local function Collect(...)
    local out = {}
    for i = 1, select("#", ...) do
        local r = select(i, ...)
        if r then out[#out + 1] = r end
    end
    return out
end

local WINDOWS = {
    { name = "EDMBreakdownBrowser", extras = function(f)
        local tb = f.closeBtn and f.closeBtn:GetParent()
        return Collect(tb and tb.bg)
    end },
    { name = "EDMDetailWindow", extras = function()
        local tb = EDM.DetailWindow and EDM.DetailWindow.titleBar
        return Collect(tb and tb.bg, tb and tb.topAccent)
    end },
    { name = "EDMSpellDetailFrame", extras = function(f)
        return Collect(f.titleBar and f.titleBar.bg)
    end },
    { name = "EDMGraphFrame", extras = function(f)
        -- Its title strip and top gradient are anonymous; so is the thin
        -- four-sided glow it uses as a shadow, which the real one replaces.
        local out = {}
        for _, r in ipairs({ f:GetRegions() }) do
            if r.GetDrawLayer then
                local layer, sub = r:GetDrawLayer()
                if layer == "BACKGROUND" and sub == -8 then out[#out + 1] = r end
            end
        end
        local tb = EDM.Graph and EDM.Graph.titleBar
        if tb then
            for _, r in ipairs({ tb:GetRegions() }) do
                if r.GetObjectType and r:GetObjectType() == "Texture" then
                    local layer = r:GetDrawLayer()
                    local h = r:GetHeight()
                    if layer == "BACKGROUND" or (h and h <= 2) then out[#out + 1] = r end
                end
            end
        end
        return out
    end },
}

function Nova:GlassWindows()
    local on = self:IsActive()
    for _, w in ipairs(WINDOWS) do
        local f = _G[w.name]
        if f and (f._novaGlass or on) then
            self:Glass(f, (not f._novaGlass) and w.extras(f) or nil, "window")
        end
    end
end

-- Windows that other modules own (the tools) join the same list by name; they
-- have no square title strip of their own to take off.
function Nova:AddWindow(name, extras)
    for _, w in ipairs(WINDOWS) do
        if w.name == name then return end
    end
    WINDOWS[#WINDOWS + 1] = { name = name, extras = extras or function() return {} end }
end

-- Those windows are built on first use, by modules that load after this
-- file. Their builders are wrapped once, the first time Nova styles.
local function WatchWindows()
    if Nova._watching then return end
    Nova._watching = true
    local function after(tbl, method)
        if not (tbl and tbl[method]) then return end
        local orig = tbl[method]
        tbl[method] = function(...)
            local a, b, c = orig(...)
            Nova:GlassWindows()
            return a, b, c
        end
    end
    after(EDM.BreakdownBrowser, "Create")
    after(EDM.DetailWindow, "Initialize")
    after(EDM.DetailWindow, "CreateSpellDetailFrame")
    after(EDM.Graph, "Initialize")

    -- The breakdown browser repaints its chips and rows on every refresh,
    -- so the kit look is laid over each refresh.
    local bb = EDM.BreakdownBrowser
    if bb and bb.Refresh then
        local orig = bb.Refresh
        bb.Refresh = function(s, ...)
            local a, b, c = orig(s, ...)
            local ok, err = pcall(Nova.KitBrowser, Nova, s)
            if not ok and EDM.Utils and EDM.Utils.LogError then
                EDM.Utils.LogError("UI", "KitBrowser: " .. tostring(err))
            end
            return a, b, c
        end
    end
end

-- ── Kit: spell lists ────────────────────────────────────────────────────────
-- The design's breakdown rows: no fill across the whole row, but a slim
-- groove between the name and the numbers with the share as a short bar in
-- it, and a hairline under each row. Used by the bar tooltip and by the
-- breakdown browser.

-- A row width read once, the same way and for the same reason as in KitRow.
local function LayoutWidth(frame)
    local ok, w = pcall(frame.GetSize, frame)
    if ok and type(w) == "number" and not (issecretvalue and issecretvalue(w)) and w > 0 then return w end
    return nil
end

-- Groove of fixed width `gw` ending `right` px from the row's right edge.
local function KitListRow(row, gw, right, kit)
    local k = row._kitRow
    if not k then
        if not kit then return nil end
        k = { groove = NewThree(row, "kit_slider_track", "BORDER", 1) }
        k.fill = row:CreateTexture(nil, "BORDER", nil, 2)
        k.fill:SetTexture(TEX .. "kit_slider_fill")
        k.fill:SetHeight(6)
        k.fill:Hide()
        k.line = row:CreateTexture(nil, "BACKGROUND", nil, 2)
        k.line:SetTexture(WHITE)
        k.line:SetHeight(1)
        k.line:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
        k.line:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
        k.line:SetVertexColor(1, 1, 1, 0.06)
        k.line:Hide()
        row._kitRow = k
    end
    if kit then
        local g = k.groove
        g.l:ClearAllPoints(); g.l:SetSize(8, 8)
        g.l:SetPoint("LEFT", row, "RIGHT", -(right + gw), 0)
        g.r:ClearAllPoints(); g.r:SetSize(8, 8)
        g.r:SetPoint("RIGHT", row, "RIGHT", -right, 0)
        ThreeShown(g, true)
        k.fill:ClearAllPoints()
        k.fill:SetPoint("LEFT", g.l, "LEFT", 1, 0)
        k.fill:Show()
        k.line:Show()
    else
        ThreeShown(k.groove, false)
        k.fill:Hide()
        k.line:Hide()
    end
    return k
end

local function KitFillWidth(k, gw, ratio)
    if k then k.fill:SetWidth(math.max(1, (gw - 2) * math.max(0, math.min(1, ratio or 0)))) end
end

local TT_GROOVE, TT_NUMBERS = 64, 154     -- the tooltip's numbers block: see TT:Create
local BB_GROOVE, BB_NUMBERS = 120, 156    -- the browser's: see CreateSpellRow

function Nova:KitTooltip(tt, spells, barColor, targets)
    local f = tt and tt.frame
    if not f then return end
    local kit = self:KitOn()
    if f.topLine then f.topLine:SetAlpha(kit and 0 or 1) end
    local function style(row, ratio, r, g, b)
        local k = KitListRow(row, TT_GROOVE, TT_NUMBERS, kit)
        if kit and k then
            row.bg:SetAlpha(0)
            row.bar:SetAlpha(0)
            KitFillWidth(k, TT_GROOVE, ratio)
            k.fill:SetVertexColor(r, g, b, 1)
            row.name:SetPoint("RIGHT", row, "RIGHT", -(TT_NUMBERS + TT_GROOVE + 6), 0)
        elseif k then
            row.bg:SetAlpha(1)
            row.bar:SetAlpha(1)
            row.name:SetPoint("RIGHT", row, "RIGHT", -(TT_NUMBERS + 4), 0)
        end
    end
    local maxAmt = (spells and spells[1] and spells[1].amount) or 1
    if type(maxAmt) ~= "number" or maxAmt <= 0 then maxAmt = 1 end
    local c = barColor or {}
    for i, row in ipairs(f.rows or {}) do
        local sp = spells and spells[i]
        if sp and row:IsShown() then
            local amt = type(sp.amount) == "number" and sp.amount or 0
            style(row, amt / maxAmt, math.min(1, (c[1] or 0.5) * 1.3), math.min(1, (c[2] or 0.5) * 1.3), math.min(1, (c[3] or 0.5) * 1.3))
        end
    end
    local tMax = (targets and targets[1] and targets[1].amount) or 1
    if type(tMax) ~= "number" or tMax <= 0 then tMax = 1 end
    for j, row in ipairs(f.trows or {}) do
        local t = targets and targets[j]
        if t and row:IsShown() then
            local amt = type(t.amount) == "number" and t.amount or 0
            style(row, amt / tMax, 0.95, 0.62, 0.22)
        end
    end
end

function Nova:KitBrowser(bb)
    local f = bb and bb.frame
    if not (f and f:IsShown()) then return end
    local kit = self:KitOn()
    -- The mode-coloured rule under the title: the kit panel has its own edge.
    if f.accent then f.accent:SetAlpha(kit and 0 or 1) end

    local function chip(c, selected)
        if not c then return end
        if not c._kitChip then
            if not kit then return end
            c._kitChip = NewNine(c, "kit_card", "BACKGROUND", 1)
        end
        local o = c._kitChip
        if kit and c:IsShown() then
            NineSpan(o, c, 6)
            NineFile(o, selected and "kit_card_sel" or "kit_card")
            NineAlpha(o, selected and 1 or 0.8)
            NineShown(o, true)
            c.bg:SetAlpha(0)
            c.underline:SetAlpha(0)
        else
            NineShown(o, false)
            c.bg:SetAlpha(1)
            c.underline:SetAlpha(1)
        end
    end
    for _, c in ipairs(f.playerChips or {}) do chip(c, c._guid ~= nil and c._guid == bb.selectedGUID) end
    for _, c in ipairs(f.segChips or {}) do chip(c, c._segIndex ~= nil and c._segIndex == bb.segmentIndex) end

    for _, row in ipairs(f.spellRows or {}) do
        local k = KitListRow(row, BB_GROOVE, BB_NUMBERS, kit)
        if k and not k.hooked then
            -- The browser sizes its full-row fill from the share; that width,
            -- over the row width it was measured against, is the share.
            k.hooked = true
            hooksecurefunc(row.fill, "SetWidth", function(_, fw)
                k.w = k.w or LayoutWidth(row)
                if type(fw) == "number" and k.w and k.w > 22 then
                    k.ratio = fw / (k.w - 22)
                end
                if k.on then KitFillWidth(k, BB_GROOVE, k.ratio) end
            end)
            row:HookScript("OnSizeChanged", function(_, w) k.w = w end)
            hooksecurefunc(row.fill, "SetVertexColor", function(_, r, g, b)
                k.fill:SetVertexColor(math.min(1, (r or 0.5) * 1.7), math.min(1, (g or 0.5) * 1.7), math.min(1, (b or 0.5) * 1.7), 1)
            end)
            -- first time: the fill was sized before the hook existed
            local fw = LayoutWidth(row.fill)
            k.w = k.w or LayoutWidth(row)
            if fw and k.w and k.w > 22 then k.ratio = fw / (k.w - 22) end
            local r, g, b = row.fill:GetVertexColor()
            k.fill:SetVertexColor(math.min(1, (r or 0.5) * 1.7), math.min(1, (g or 0.5) * 1.7), math.min(1, (b or 0.5) * 1.7), 1)
        end
        if k then
            k.on = kit
            if kit then
                row.fill:SetAlpha(0)
                KitFillWidth(k, BB_GROOVE, k.ratio)
                row.name:SetPoint("RIGHT", row, "RIGHT", -(BB_NUMBERS + BB_GROOVE + 8), 0)
            else
                row.fill:SetAlpha(1)
                row.name:SetPoint("RIGHT", row, "RIGHT", -(BB_NUMBERS - 4), 0)
            end
        end
    end
end

-- ── Bars ────────────────────────────────────────────────────────────────────

local function BuildBar(bar)
    local n = {}
    local sb = bar.statusBar

    -- Track: the full-length pill the fill runs along. On the bar itself, so
    -- it sits under the status bar frame.
    n.track = NewPill(bar, "BORDER", 1)

    -- Fill ends. The status bar's own texture is the body; these two caps
    -- hang off its outer edges, so they move with the fill wherever the
    -- engine puts it. The status bar is inset by half a pill on each side
    -- (see StyleBar), so a full bar exactly covers the track and an empty
    -- one still reads as a small dot rather than collapsing.
    local fill = sb:GetStatusBarTexture()
    n.capL = sb:CreateTexture(nil, "ARTWORK", nil, 1)
    n.capL:SetTexture(CAP)
    n.capL:SetPoint("TOPRIGHT", fill, "TOPLEFT")
    n.capL:SetPoint("BOTTOMRIGHT", fill, "BOTTOMLEFT")
    n.capR = sb:CreateTexture(nil, "ARTWORK", nil, 1)
    n.capR:SetTexture(CAP)
    n.capR:SetTexCoord(1, 0, 0, 1)
    n.capR:SetPoint("TOPLEFT", fill, "TOPRIGHT")
    n.capR:SetPoint("BOTTOMLEFT", fill, "BOTTOMRIGHT")

    local r, g, b, a = sb:GetStatusBarColor()
    n.capL:SetVertexColor(r or 1, g or 1, b or 1, a or 1)
    n.capR:SetVertexColor(r or 1, g or 1, b or 1, a or 1)
    -- Every render path colours the fill through SetStatusBarColor; the
    -- caps follow it from here.
    hooksecurefunc(sb, "SetStatusBarColor", function(_, cr, cg, cb, ca)
        n.capL:SetVertexColor(cr or 1, cg or 1, cb or 1, ca or 1)
        n.capR:SetVertexColor(cr or 1, cg or 1, cb or 1, ca or 1)
    end)

    -- Give the caps the skin's own bar texture, cut round by a mask, so a
    -- striped or carbon fill keeps its look right to the rounded end. Without
    -- mask support they keep the plain round cap texture they start with.
    if sb.CreateMaskTexture then
        n.capLMask = sb:CreateMaskTexture()
        n.capLMask:SetTexture(CAP, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        n.capLMask:SetAllPoints(n.capL)
        n.capL:AddMaskTexture(n.capLMask)
        n.capRMask = sb:CreateMaskTexture()
        n.capRMask:SetTexture(TEX .. "nova_cap_r", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        n.capRMask:SetAllPoints(n.capR)
        n.capR:AddMaskTexture(n.capRMask)
        n.capsMasked = true
    end

    -- Round icon.
    if bar.textOverlay and bar.textOverlay.CreateMaskTexture and bar.icon then
        n.mask = bar.textOverlay:CreateMaskTexture()
        n.mask:SetTexture(DISC, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        n.mask:SetAllPoints(bar.icon)
    end

    -- Rank badge: a small disc behind the rank number, gold / silver /
    -- bronze for the podium. Under the number, above the fill.
    if bar.textOverlay and bar.rankText then
        n.rankDisc = bar.textOverlay:CreateTexture(nil, "ARTWORK")
        n.rankDisc:SetTexture(DISC)
        n.rankDisc:SetPoint("CENTER", bar.rankText, "CENTER", 0, 0)
        n.rankDisc:Hide()
    end

    -- Kit artwork for the row: the recessed track, a white glow over it for
    -- hover and the own row (tinted with the accent), and a ring around the
    -- round icon. Shown only under the Epic skin.
    n.kTrack = NewThree(bar, "kit_track", "BORDER", 1)
    n.kGlow = NewThree(bar, "kit_trackhover", "BORDER", 2)
    -- The design's row: a card behind the whole row and, when the row is
    -- wide enough, a slim groove between the name and the numbers that the
    -- fill runs in (see Nova:KitRow).
    n.kCard = NewNine(bar, "kit_card", "BACKGROUND", 1)
    n.kGroove = NewThree(bar, "kit_slider_track", "BORDER", 1)
    -- The width arrives with the event, so the layout never has to read it
    -- back from the frame (Nova reads no sizes; see the header).
    bar:HookScript("OnSizeChanged", function(self, w)
        local nn = self._nova
        if nn and nn.kit and w then
            nn.w = w
            Nova:KitRow(self)
        end
    end)
    if bar.textOverlay and bar.icon then
        n.kRing = bar.textOverlay:CreateTexture(nil, "OVERLAY", nil, 2)
        n.kRing:SetTexture(TEX .. "kit_iconring")
        n.kRing:SetPoint("TOPLEFT", bar.icon, "TOPLEFT", -1, 1)
        n.kRing:SetPoint("BOTTOMRIGHT", bar.icon, "BOTTOMRIGHT", 1, -1)
        n.kRing:Hide()
    end

    -- Hover lifts the track a little instead of drawing a box over the row.
    bar:HookScript("OnEnter", function(self)
        local nn = self._nova
        if nn and nn.on then
            if nn.kit then
                nn.hover = true
                Nova:KitGlow(nn)
            elseif ((EDM.db and EDM.db.profile.bars) or {}).glowOnHover ~= false then
                PillColor(nn.track, nn.trackR or 1, nn.trackG or 1, nn.trackB or 1, (nn.trackA or 0.07) + 0.08)
            end
        end
    end)
    bar:HookScript("OnLeave", function(self)
        local nn = self._nova
        if nn and nn.on then
            if nn.kit then
                nn.hover = false
                Nova:KitGlow(nn)
            else
                PillColor(nn.track, nn.trackR or 1, nn.trackG or 1, nn.trackB or 1, nn.trackA or 0.07)
            end
        end
    end)

    bar._nova = n
    return n
end

function Nova:StyleBar(bar)
    if not (bar and bar.statusBar) then return end
    local on = self:IsActive()
    local n = bar._nova
    if not n then
        if not on then return end
        n = BuildBar(bar)
    end
    n.on = on

    local sb = bar.statusBar
    if on then
        local profile = (EDM.db and EDM.db.profile) or {}
        local db = profile.bars or {}
        local fx = profile.effects or {}
        local h = db.height or 20
        local half = h / 2

        local iconOn = (fx.iconShape ~= "none" and db.showIcon ~= false)
        local iconSz = db.iconSize or 0
        if iconSz <= 0 then iconSz = h - 2 end
        local trackLeft = iconOn and (iconSz + 1 + 4) or 0

        PillSpan(n.track, bar, trackLeft, 0, h)
        n.kit = self:KitOn()
        if n.kit then
            ThreeSpan(n.kTrack, bar, trackLeft, 0, h)
            ThreeSpan(n.kGlow, bar, trackLeft, 0, h)
            ThreeShown(n.kTrack, true)
            PillShown(n.track, false)
        else
            ThreeShown(n.kTrack, false)
            ThreeShown(n.kGlow, false)
            PillShown(n.track, true)
        end
        if n.kRing then n.kRing:SetShown(n.kit and iconOn) end
        self:TrackTone(bar, n.isPlayer)

        sb:ClearAllPoints()
        sb:SetPoint("TOPLEFT", bar, "TOPLEFT", trackLeft + half, 0)
        sb:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -half, 0)
        n.capL:SetWidth(half)
        n.capR:SetWidth(half)
        if n.capsMasked then
            local fill = sb:GetStatusBarTexture()
            local file = fill and fill:GetTexture()
            if file then
                n.capL:SetTexture(file)
                n.capR:SetTexture(file)
                -- the outermost slivers of the texture, so the ends continue it
                n.capL:SetTexCoord(0, 0.06, 0, 1)
                n.capR:SetTexCoord(0.94, 1, 0, 1)
            end
        end
        n.capL:Show()
        n.capR:Show()

        if n.rankDisc then
            n.rankDisc:SetSize(h - 5, h - 5)
        end

        -- The skin's rectangular bar decorations -- gloss strips, edge
        -- accents, inner glows, borders -- span the whole row and would draw
        -- square corners over the pill. Their colours live on in the fill,
        -- the spark and the accent. ApplySettings shows them again whenever
        -- the frame is switched off.
        for _, key in ipairs({ "_edmOverlay", "_edmOverlay2", "_edmAccentTop", "_edmAccentBot",
                               "_edmAccentLeft", "_edmGlowTop", "_edmGlowBot", "_edmBorderEdges",
                               "_edmIconRing" }) do
            if bar[key] then bar[key]:Hide() end
        end
        if sb._edmTopHighlight then sb._edmTopHighlight:Hide() end

        if n.mask and not n.masked then
            bar.icon:AddMaskTexture(n.mask)
            n.masked = true
        end

        -- What the pill replaces: the row background, the rectangular hover
        -- and gloss layers, and the square #1 edge.
        if bar.bg then bar.bg:SetAlpha(0) end
        if bar.highlight then bar.highlight:SetAlpha(0) end
        if bar.gloss then bar.gloss:SetAlpha(0) end
        if bar.shadow then bar.shadow:SetAlpha(0) end
        if bar._rankAccent then bar._rankAccent:Hide() end

        -- Text starts inside the pill, clear of the round end.
        if bar.rankText and bar.rankText:IsShown() then
            bar.rankText:SetPoint("LEFT", bar, "LEFT", trackLeft + math.floor(h * 0.35), 0)
        elseif bar.nameText then
            bar.nameText:SetPoint("LEFT", bar, "LEFT", trackLeft + half, 0)
        end
        -- And the last column ends before the right one.
        if bar.cols and UI.ActiveBarColumns then
            local active = UI:ActiveBarColumns()
            local last = active[#active] and bar.cols[active[#active]]
            if last then last:SetPoint("RIGHT", bar, "RIGHT", -(half + 1), 0) end
        end
        if n.kit then
            self:KitRow(bar)
        else
            NineShown(n.kCard, false)
            ThreeShown(n.kGroove, false)
        end
    else
        PillShown(n.track, false)
        n.kit = false
        ThreeShown(n.kTrack, false)
        ThreeShown(n.kGlow, false)
        NineShown(n.kCard, false)
        ThreeShown(n.kGroove, false)
        if n.kRing then n.kRing:Hide() end
        n.capL:Hide()
        n.capR:Hide()
        if n.rankDisc then n.rankDisc:Hide() end
        sb:ClearAllPoints()
        sb:SetAllPoints(bar)
        if n.mask and n.masked then
            bar.icon:RemoveMaskTexture(n.mask)
            n.masked = false
        end
        if bar.bg then bar.bg:SetAlpha(1) end
        if bar.highlight then bar.highlight:SetAlpha(1) end
        if bar.gloss then bar.gloss:SetAlpha(1) end
        if bar.shadow then bar.shadow:SetAlpha(1) end
    end
end

-- The design's row layout under the kit:
--   [rank ring] [class icon in a ring] Name   [=====groove=====]  numbers
-- on a card that spans the row. The groove only appears when the row has
-- room for it; on a narrow meter the fill runs behind the name and the
-- numbers instead, inside the card, as before. Everything here is anchors
-- and arithmetic on settings -- no value and no size is read from a frame.
local KIT_GROOVE_MIN = 100   -- px left between name start and numbers for a groove

function Nova:KitRow(bar)
    local n = bar and bar._nova
    if not (n and n.kit) then return end
    local sb = bar.statusBar
    local profile = (EDM.db and EDM.db.profile) or {}
    local db = profile.bars or {}
    local fx = profile.effects or {}
    local h = db.height or 20

    ThreeShown(n.kTrack, false)
    NineSpan(n.kCard, bar, 6)
    NineShown(n.kCard, true)

    local x = 5
    local badge = math.max(10, h - 6)
    if bar.rankText and bar.rankText:IsShown() then
        bar.rankText:ClearAllPoints()
        bar.rankText:SetPoint("CENTER", bar, "LEFT", x + badge / 2, 0)
        if n.rankDisc then n.rankDisc:SetSize(badge, badge) end
        x = x + badge + 5
    end
    local iconOn = (fx.iconShape ~= "none" and db.showIcon ~= false)
    if iconOn and bar.icon then
        -- "Icon Size" (0 = automatic) -- the row ignored it before.
        local s = math.max(10, h - 6)
        if (db.iconSize or 0) > 0 then s = math.max(8, math.min(db.iconSize, h - 2)) end
        bar.icon:ClearAllPoints()
        bar.icon:SetSize(s, s)
        bar.icon:SetPoint("LEFT", bar, "LEFT", x + 1, 0)
        x = x + s + 7
    end

    -- Width of the numbers, from the same settings the columns are laid out
    -- with (UI:LayoutBarColumns): font size times the column's em width.
    local active = (UI.ActiveBarColumns and UI:ActiveBarColumns()) or {}
    local vsize = db.valueFontSize or ((db.fontSize or 11) - 1)
    local numW = 8
    for i, key in ipairs(active) do
        numW = numW + math.floor(vsize * ((UI.BAR_COLUMN_EM and UI.BAR_COLUMN_EM[key]) or 4)) + (i > 1 and 4 or 0)
    end
    local last = bar.cols and active[#active] and bar.cols[active[#active]]
    if last then last:SetPoint("RIGHT", bar, "RIGHT", -8, 0) end
    local leftmost = bar.cols and active[1] and bar.cols[active[1]]

    bar.nameText:ClearAllPoints()
    bar.nameText:SetPoint("LEFT", bar, "LEFT", x, 0)

    -- The width normally arrives with OnSizeChanged. A row that already had
    -- its size when the kit came on never gets that event, and without a
    -- width every row fell back to the narrow layout (2.48.0). So it is
    -- asked once. A row's width is pure layout -- the window's -- never a
    -- meter value, and is checked for a protected value all the same.
    if not n.w then
        local ok, w = pcall(bar.GetSize, bar)
        if ok and type(w) == "number" and not (issecretvalue and issecretvalue(w)) and w > 0 then
            n.w = w
        end
    end

    local avail = (n.w or 0) - x - numW
    sb:ClearAllPoints()
    if avail >= KIT_GROOVE_MIN then
        local nameW = math.floor(math.max(50, math.min(150, avail * 0.42)))
        bar.nameText:SetPoint("RIGHT", bar, "LEFT", x + nameW, 0)
        local gx1, gx2 = x + nameW + 6, -(numW + 4)
        local gh = math.max(6, math.floor(h * 0.42))
        ThreeSpan(n.kGroove, bar, gx1, gx2, gh)
        ThreeShown(n.kGroove, true)
        local fh = math.max(4, gh - 2)
        local fhalf = fh / 2
        sb:SetPoint("LEFT", bar, "LEFT", gx1 + 1 + fhalf, 0)
        sb:SetPoint("RIGHT", bar, "RIGHT", gx2 - 1 - fhalf, 0)
        sb:SetHeight(fh)
        n.capL:SetWidth(fhalf)
        n.capR:SetWidth(fhalf)
    else
        if leftmost then
            bar.nameText:SetPoint("RIGHT", leftmost, "LEFT", -6, 0)
        else
            bar.nameText:SetPoint("RIGHT", bar, "RIGHT", -8, 0)
        end
        ThreeShown(n.kGroove, false)
        local fh = math.max(6, h - 6)
        local fhalf = fh / 2
        local fx1 = math.max(3, x - 5)
        sb:SetPoint("LEFT", bar, "LEFT", fx1 + fhalf, 0)
        sb:SetPoint("RIGHT", bar, "RIGHT", -(3 + fhalf), 0)
        sb:SetHeight(fh)
        n.capL:SetWidth(fhalf)
        n.capR:SetWidth(fhalf)
    end
    ThreeSpan(n.kGlow, bar, 0, 0, h)
end

-- Row tone: the local player's track is a touch brighter, which is what the
-- self-highlight did for the old row background.
function Nova:TrackTone(bar, isPlayer, cr, cg, cb, rank)
    local n = bar and bar._nova
    if not (n and n.on) then return end
    n.isPlayer = isPlayer
    -- Under the kit the ring around the class icon takes the class colour,
    -- as in the design.
    if n.kit and n.kRing and cr then
        if n.kRing.SetDesaturated then n.kRing:SetDesaturated(true) end
        n.kRing:SetVertexColor(cr, cg, cb, 1)
    end
    local profile = (EDM.db and EDM.db.profile) or {}
    local displayDB, barsDB, colorsDB = profile.display or {}, profile.bars or {}, profile.colors or {}

    -- "Zebra Stripes" and "Class Color BG" belong to the flat row background
    -- the glass replaces (ApplyBarBackground paints it, Nova then hides it),
    -- so both did nothing under the default look. They act on the track now.
    local zebra = barsDB.zebraStripes ~= false and type(rank) == "number" and rank % 2 == 0
    local classBg = (barsDB.classColorBackground or colorsDB.classColorBackground) and cr

    n.trackA = (displayDB.highlightSelf and isPlayer) and 0.13 or 0.07
    if zebra then n.trackA = n.trackA + 0.03 end
    -- Tinted with the skin's accent, lifted towards white so it reads as a
    -- groove in the glass rather than a coloured bar of its own.
    local r, g, b = self:Accent()
    n.trackR, n.trackG, n.trackB = r * 0.5 + 0.5, g * 0.5 + 0.5, b * 0.5 + 0.5
    if classBg then
        n.trackR, n.trackG, n.trackB = cr, cg, cb
        n.trackA = math.max(n.trackA, 0.15)
    end
    if n.kit then
        -- The card artwork: even rows a touch stronger, the class colour as
        -- a dark tint of the graphite (multiplied, so it stays dark).
        NineAlpha(n.kCard, (barsDB.zebraStripes ~= false and not zebra) and 0.82 or 1)
        if classBg then
            NineTint(n.kCard, cr, cg, cb, 1)
        else
            NineTint(n.kCard, nil, nil, nil, 1)
        end
        self:KitGlow(n)
    else
        PillColor(n.track, n.trackR, n.trackG, n.trackB, n.trackA)
    end
end

-- The own row's glow colour: the accent, unless "Highlight Color" has been
-- changed from its white default -- then that colour, which the setting
-- promises and the glass had been ignoring.
local function OwnGlowColor(self)
    local sc = EDM.db and EDM.db.profile and EDM.db.profile.colors
               and EDM.db.profile.colors.selfHighlightColor
    if sc and sc.r and not (math.abs(sc.r - 1) < 0.01 and math.abs(sc.g - 1) < 0.01 and math.abs(sc.b - 1) < 0.01) then
        return sc.r, sc.g, sc.b
    end
    return self:Accent()
end

-- The kit row glow: off for an ordinary row, faint for the own row (the
-- self-highlight), stronger under the mouse ("Glow on Hover" switches the
-- latter off). Tinted with the skin accent.
function Nova:KitGlow(n)
    if not (n and n.kGlow) then return end
    local profile = (EDM.db and EDM.db.profile) or {}
    local own = (profile.display or {}).highlightSelf and n.isPlayer
    local hover = n.hover and (profile.bars or {}).glowOnHover ~= false
    local a = (hover and 0.55) or (own and 0.28) or 0
    if a > 0 then
        local r, g, b
        if own and not hover then r, g, b = OwnGlowColor(self) else r, g, b = self:Accent() end
        ThreeColor(n.kGlow, r, g, b, a)
        ThreeShown(n.kGlow, true)
    else
        ThreeShown(n.kGlow, false)
    end
end

local PODIUM = {
    { 1.00, 0.80, 0.28, 0.60 },   -- gold
    { 0.80, 0.84, 0.92, 0.50 },   -- silver
    { 0.86, 0.55, 0.30, 0.50 },   -- bronze
}

function Nova:RankBadge(bar, rank)
    local n = bar and bar._nova
    if not (n and n.rankDisc) then return end
    local txt = bar.rankText and bar.rankText:IsShown() and bar.rankText:GetText()
    if not (n.on and txt and txt ~= "" and type(rank) == "number") then
        n.rankDisc:Hide()
        return
    end
    if n.kit then
        -- Kit: an outlined ring around the number, as in the design -- the
        -- ring artwork tinted amber for first place, silver and bronze for
        -- second and third, slate for the rest.
        local file = "kit_iconring"
        local tint = (rank == 1 and { 1.00, 0.62, 0.12 })
                  or (rank == 2 and { 0.82, 0.86, 0.95 })
                  or (rank == 3 and { 0.92, 0.56, 0.30 })
                  or { 0.62, 0.67, 0.76 }
        -- "Rank Colors" (Appearance): the three colours chosen there replace
        -- the built-in podium tints once "Use Rank Colors" is on.
        local cdb = EDM.db and EDM.db.profile and EDM.db.profile.colors
        local rc = cdb and cdb.useRankColors and rank and rank <= 3 and cdb.rankColors and cdb.rankColors[rank]
        if rc and rc.r then tint = { rc.r, rc.g, rc.b } end
        if n.rankFile ~= file then
            n.rankFile = file
            n.rankDisc:SetTexture(TEX .. file)
        end
        if n.rankDisc.SetDesaturated then n.rankDisc:SetDesaturated(true) end
        n.rankDisc:SetVertexColor(tint[1], tint[2], tint[3], 1)
        n.rankDisc:Show()
        return
    end
    if n.rankFile then
        n.rankFile = nil
        n.rankDisc:SetTexture(DISC)
        if n.rankDisc.SetDesaturated then n.rankDisc:SetDesaturated(false) end
    end
    local c = PODIUM[rank] or { 1, 1, 1, 0.12 }
    n.rankDisc:SetVertexColor(c[1], c[2], c[3], c[4])
    n.rankDisc:Show()
end

function Nova:StyleAll()
    for _, bar in ipairs(UI.barPool or {}) do self:StyleBar(bar) end
    for _, inst in pairs(UI.instances or {}) do
        self:StyleWindow(inst)
        if inst.UpdateLayout then inst:UpdateLayout() end
        if inst.UpdateColumnHeader then pcall(inst.UpdateColumnHeader, inst) end
    end

    -- Popups that already exist follow the switch right away; the rest are
    -- picked up when they first open.
    for _, name in ipairs({ "EDMSpellTooltip", "EDMTooltip", "EDMReportMenu" }) do
        local f = _G[name]
        if f and (f._novaGlass or self:IsActive()) then
            self:Glass(f, nil, name ~= "EDMReportMenu" and "tooltip" or nil)
        end
    end
    for _, inst in pairs(UI.instances or {}) do
        if inst.customMenu and (inst.customMenu._novaGlass or self:IsActive()) then self:Glass(inst.customMenu) end
        if inst.segmentMenu and (inst.segmentMenu._novaGlass or self:IsActive()) then self:Glass(inst.segmentMenu) end
    end

    WatchWindows()
    self:GlassWindows()

    -- The report menu belongs to the core and is only built on first use,
    -- so its opener is wrapped, once.
    local core = EDM.Core
    if core and core.ShowReportMenu and not core._novaReport then
        core._novaReport = true
        local origReport = core.ShowReportMenu
        core.ShowReportMenu = function(c, ...)
            origReport(c, ...)
            Nova:Glass(c.reportMenu)
        end
    end
end

-- ── Wiring ──────────────────────────────────────────────────────────────────
-- Each wrapper calls the original first, then lays Nova over the result.

local origApplySettings = UI.ApplySettings
function UI:ApplySettings(...)
    -- One-time switch to the new default for anyone still on the previous
    -- default ("Modern") or on no skin at all. A skin picked on purpose is
    -- left alone. The flag is set first: Skins:Set calls back in here.
    local p = EDM.db and EDM.db.profile
    -- Epic is the default skin. A profile without one -- a new character, a
    -- new or reset profile -- gets it applied in full (bar metrics, fonts,
    -- colours), every time that happens, not only once. The flags below are
    -- set too, so the one-time switches for older profiles do not run on
    -- top of it.
    if p and p.skin == nil and Skins.Set then
        p._novaIntro, p._kitIntro, p._kitRows, p._kitBrand, p._kitFont = true, true, true, true, true
        Skins:Set(KIT_SKIN)
        return
    end
    -- Older profiles: those on a previous default ("Modern", then "Nova")
    -- get Epic one time. A skin picked on purpose is left alone. Each flag
    -- is set first: Skins:Set calls back in here.
    if p and not p._novaIntro then
        p._novaIntro = true
    end
    if p and not p._kitIntro then
        p._kitIntro = true
        if (p.skin == "Modern" or p.skin == "Nova") and Skins.Set then
            Skins:Set(KIT_SKIN)
            return
        end
    end
    -- 2.50.0 moved Epic's accent from cyan to the logo's orange. Profiles on
    -- Epic carry the old cyan in their own title-bar settings (Skins:Set
    -- copies it there); only that exact colour is replaced, so an accent
    -- someone picked themselves stays.
    if p and not p._kitBrand then
        p._kitBrand = true
        local ac = p.titleBar and p.titleBar.accentColor
        if p.skin == KIT_SKIN and ac and math.abs((ac.r or 0) - 0.30) < 0.01
           and math.abs((ac.g or 0) - 0.78) < 0.01 and math.abs((ac.b or 0) - 1.00) < 0.01 then
            local o = EDM.Constants.BRAND.orange
            p.titleBar.accentColor = { r = o.r, g = o.g, b = o.b, a = ac.a or 1 }
        end
    end
    -- 2.51.0 made Liberation Sans Bold the default font. Profiles on Epic
    -- that still carry one of the previous defaults ("Arial Narrow" from the
    -- skin, "Friz Quadrata TT" from the addon) get it; a font picked on
    -- purpose stays. Not on Chinese / Korean clients, where it has no glyphs.
    if p and not p._kitFont then
        p._kitFont = true
        local C = EDM.Constants
        if p.skin == KIT_SKIN and not C.FONT_IS_CJK then
            for _, key in ipairs({ "bars", "titleBar", "statusBar", "tooltip" }) do
                local t = p[key]
                if t and (t.font == nil or t.font == "Arial Narrow" or t.font == "Friz Quadrata TT") then
                    t.font = C.DEFAULT_FONT_NAME
                end
            end
        end
    end
    -- 2.47.2 gave Epic its card rows with taller bars and a larger font.
    -- Profiles that were switched to Epic in 2.47.0 still carry Nova's bar
    -- metrics; they get the skin applied once more so the rows fit.
    if p and not p._kitRows then
        p._kitRows = true
        if p.skin == KIT_SKIN and Skins.Set then
            Skins:Set(KIT_SKIN)
            return
        end
    end
    origApplySettings(self, ...)
    Nova:StyleAll()
end

local origCreateBar = UI.CreateBar
function UI:CreateBar(...)
    local bar = origCreateBar(self, ...)
    Nova:StyleBar(bar)
    return bar
end

local origCreateNewInstance = UI.CreateNewInstance
function UI:CreateNewInstance(...)
    local inst = origCreateNewInstance(self, ...)
    if inst then
        Nova:StyleWindow(inst)
        if inst.UpdateLayout then inst:UpdateLayout() end
    end
    return inst
end

local origApplyBarBackground = UI.ApplyBarBackground
function UI:ApplyBarBackground(bar, r, g, b, rank, isPlayer, ...)
    origApplyBarBackground(self, bar, r, g, b, rank, isPlayer, ...)
    Nova:TrackTone(bar, isPlayer, r, g, b, rank)
end

-- The spell tooltip is built inside MainFrame's own scope on first hover;
-- its global name is the way to reach it. Errors still surface to the
-- pcall around the call site, which shows the fallback tooltip.
local origShowBarTooltip = UI.ShowBarTooltip
function UI:ShowBarTooltip(...)
    origShowBarTooltip(self, ...)
    local tt = _G.EDMSpellTooltip
    if tt and not tt._novaGlass and Nova:IsActive() then Nova:Glass(tt, nil, "tooltip") end
end

-- The spell list inside that tooltip: the kit's groove rows (KitTooltip).
-- The tooltip object is MainFrame's UI.SpellTooltip; its own calls go
-- through the same table, so replacing the method covers them.
local SpellTT = UI.SpellTooltip
if SpellTT and SpellTT.Show then
    local origTTShow = SpellTT.Show
    SpellTT.Show = function(self, anchor, headerText, subHeaderText, spells, barColor, isHeal, targets, targetsTitle, ...)
        origTTShow(self, anchor, headerText, subHeaderText, spells, barColor, isHeal, targets, targetsTitle, ...)
        local ok, err = pcall(Nova.KitTooltip, Nova, self, spells, barColor, targets)
        if not ok and EDM.Utils and EDM.Utils.LogError then
            EDM.Utils.LogError("UI", "KitTooltip: " .. tostring(err))
        end
    end
end

local origApplyTopRank = UI.ApplyTopRank
function UI:ApplyTopRank(bar, rank, ...)
    origApplyTopRank(self, bar, rank, ...)
    if bar and bar._rankAccent and Nova:IsActive() then
        -- The square gold edge gives way to the gold rank badge.
        if bar._rankPulseAG and bar._rankPulseAG:IsPlaying() then bar._rankPulseAG:Stop() end
        bar._rankAccent:Hide()
    end
    Nova:RankBadge(bar, rank)
end
