--[[
    EpicDamageMeter - ConfigNova
    The shapes of the settings dialog: a rounded glass panel with a soft
    shadow, pill-shaped switches with round knobs, round colour swatches,
    rounded cards and selection, glass dropdown menus and a slim scrollbar.
    They apply under every settings theme (Nova, Light, Arena, Dark); the
    theme only supplies the colours. "Rounded Glass Frame" under Appearance
    turns them off, for this dialog and the meter alike.

    Purely visual. Config.lua builds every control exactly as before and then
    hands it here (Config:_Style). Nothing in this file reads or writes a
    setting, replaces a script or moves a control's hit area: getters,
    setters and click handlers stay the builders' own. Every pass runs under
    pcall, so if one fails the control simply keeps its plain look -- and
    keeps working.
]]

local ADDON_NAME, EDM = ...

local Config = EDM.Config
local Nova   = EDM.Nova
if not (Config and Nova) then return end

local P     = Config._palette
local WHITE = "Interface\\Buttons\\WHITE8X8"

-- The shapes apply under every settings theme -- the sun/moon button only
-- changes colours. The one switch that turns them off is the addon-wide
-- "Rounded Glass Frame" under Appearance, the same one the meter follows.
local function Shaped()
    return Nova:IsActive()
end

-- The light theme needs dark tints where the dark themes use light ones.
local function IsLight()
    local p = EDM.db and EDM.db.profile
    return (p and p.settingsTheme) == "light"
end

-- The kit artwork (Epic skin) for the dialog. It is dark graphite, so it
-- stands in for the dark themes only; the light theme keeps its shapes.
local function Kit()
    return Shaped() and Nova.KitOn and Nova:KitOn() and not IsLight()
end

local KTEX = Nova.TEX or "Interface\\AddOns\\EpicDamageMeter\\Textures\\"

-- The accent the kit pieces are tinted with: the logo's flame orange, so the
-- dialog matches the meter instead of carrying the theme's own accent.
local function KitAccent()
    local o = EDM.Constants and EDM.Constants.BRAND and EDM.Constants.BRAND.orange
    if o then return o.r, o.g, o.b end
    return P.ACCENT.r, P.ACCENT.g, P.ACCENT.b
end

-- A three-piece kit strip over `frame`, inset (x1 from the left, x2 from the
-- right), `h` tall and vertically centred.
local function KitStrip(frame, key, name, layer, sub, x1, x2, h)
    local o = frame[key]
    if not o then
        o = Nova.NewThree(frame, name, layer, sub)
        frame[key] = o
    end
    o.SetFile(name)
    Nova.ThreeSpan(o, frame, x1 or 0, x2 or 0, h)
    Nova.ThreeColor(o, 1, 1, 1, 1)
    Nova.ThreeShown(o, true)
    return o
end

-- ── Shared shapes ───────────────────────────────────────────────────────────

-- A square backdrop edge never shows on a rounded control. Hooked rather
-- than set once, because the controls' own hover handlers keep recolouring
-- it; outside Nova the colour passes through untouched.
local function ClearBorderWhileNova(btn)
    if not btn.SetBackdropBorderColor or btn._novaBorderHooked then return end
    btn._novaBorderHooked = true
    hooksecurefunc(btn, "SetBackdropBorderColor", function(self)
        if self._novaBusy or not Shaped() then return end
        self._novaBusy = true
        self:SetBackdropBorderColor(0, 0, 0, 0)
        self._novaBusy = false
    end)
    if Shaped() then btn:SetBackdropBorderColor(0, 0, 0, 0) end
end

-- Turn a button's flat fill into a pill: the fill becomes the body, two
-- round caps hang off its ends and follow its colour. `inset` is the gap the
-- original fill kept to the button edge (1 for a 1px border).
local function Pillify(btn, fill, inset)
    local h = btn:GetHeight()
    if not h or h < 4 then return end
    local half = h / 2
    local pill = btn._novaPill
    if not pill then
        local layer, sub = fill:GetDrawLayer()
        pill = {}
        pill.l = btn:CreateTexture(nil, layer, nil, sub)
        pill.l:SetTexture(Nova.CAP)
        pill.l:SetPoint("TOPRIGHT", fill, "TOPLEFT")
        pill.l:SetPoint("BOTTOMRIGHT", fill, "BOTTOMLEFT")
        pill.r = btn:CreateTexture(nil, layer, nil, sub)
        pill.r:SetTexture(Nova.CAP)
        pill.r:SetTexCoord(1, 0, 0, 1)
        pill.r:SetPoint("TOPLEFT", fill, "TOPRIGHT")
        pill.r:SetPoint("BOTTOMLEFT", fill, "BOTTOMRIGHT")
        local r, g, b, a = fill:GetVertexColor()
        pill.l:SetVertexColor(r, g, b, a)
        pill.r:SetVertexColor(r, g, b, a)
        hooksecurefunc(fill, "SetVertexColor", function(_, cr, cg, cb, ca)
            pill.l:SetVertexColor(cr, cg, cb, ca)
            pill.r:SetVertexColor(cr, cg, cb, ca)
        end)
        pill.inset = inset or 1
        btn._novaPill = pill
        ClearBorderWhileNova(btn)
    end
    pill.l:SetWidth(half)
    pill.r:SetWidth(half)
    fill:ClearAllPoints()
    fill:SetPoint("TOPLEFT", btn, "TOPLEFT", half, 0)
    fill:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -half, 0)
    fill:SetTexture(Nova.MID)
    pill.l:Show()
    pill.r:Show()
    return pill
end

-- Back to the flat fill the builder made (used when leaving Nova for the
-- dialog's persistent buttons; rebuilt rows never need it).
local function Unpillify(btn, fill)
    local pill = btn._novaPill
    if not pill then return end
    pill.l:Hide()
    pill.r:Hide()
    local i = pill.inset
    fill:ClearAllPoints()
    fill:SetPoint("TOPLEFT", btn, "TOPLEFT", i, -i)
    fill:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -i, i)
    fill:SetTexture(WHITE)
end

-- A rounded surface that mirrors a flat texture's colour: the flat one goes
-- invisible (alpha) but keeps receiving its colours from the hover code, and
-- every colour it is given lands on the rounded copy.
local function RoundMirror(owner, flat, x1, y1, x2, y2, layer, sub)
    if owner._novaRound then return owner._novaRound end
    local l, s = flat:GetDrawLayer()
    local round = Nova.NewRound(owner, layer or l, sub or s, x1, y1, x2, y2)
    local r, g, b, a = flat:GetVertexColor()
    Nova.RoundColor(round, r, g, b, a)
    hooksecurefunc(flat, "SetVertexColor", function(_, cr, cg, cb, ca)
        Nova.RoundColor(round, cr, cg, cb, ca)
    end)
    flat:SetAlpha(0)
    owner._novaRound = round
    return round
end

-- A round knob with a soft drop under it, like a physical switch.
local function RoundKnob(parent, knob)
    knob:SetTexture(Nova.DISC)
    if not knob._novaShadow then
        local sh = parent:CreateTexture(nil, "OVERLAY", nil, -1)
        sh:SetTexture(Nova.DISC)
        sh:SetPoint("CENTER", knob, "CENTER", 0, -1)
        local w = knob:GetWidth() or 16
        sh:SetSize(w + 2, w + 2)
        sh:SetVertexColor(0, 0, 0, 0.35)
        knob._novaShadow = sh
    end
end

-- A switch drawn from the two switch images. The builder still moves its
-- knob and colours its track; both go invisible, and the knob's anchor --
-- RIGHT when on, LEFT when off -- picks the image.
--
-- Defined here, below ClearBorderWhileNova: a local function is only visible
-- to code after it. Placed above it once, the call resolved to a missing
-- global and raised halfway through, after the track and knob were hidden
-- but before the image was set -- every switch showed as an empty box.
-- The image is set first now, so any later failure still leaves a switch.
--
-- 2.51.1: the old parts were hidden with SetAlpha(0), placed after a
-- hooksecurefunc on the knob. On the second toggle of a two-switch row and
-- on every single switch the old blue fill and square white knob were still
-- there, with the artwork drawn over them. Hiding by alpha depends on
-- nothing running later or failing earlier, so it is no longer used:
--   * the old fill and knob are re-parented to a hidden frame, which is
--     never drawn whatever anyone sets on them afterwards;
--   * the old edge is switched off and the toggle's colour method for it
--     replaced by one that does nothing (the builder calls it on every click);
--   * the artwork follows the knob through the toggle's own click, not a
--     hook on the knob's anchor.
local graveyard
local function Bury(region)
    if not graveyard then
        graveyard = CreateFrame("Frame")
        graveyard:Hide()
    end
    region:Hide()
    region:SetParent(graveyard)
end

local function KitToggle(tog)
    if tog._kitArt then return end
    -- First, so a failure further down can never leave a half-styled switch
    -- that is styled again (and fails again) on the next pass.
    local art = tog:CreateTexture(nil, "ARTWORK")
    tog._kitArt = art

    pcall(Bury, tog.fill)
    pcall(Bury, tog.knob)
    pcall(tog.SetBackdropBorderColor, tog, 0, 0, 0, 0)
    tog.SetBackdropBorderColor = function() end
    tog.SetBackdropColor = function() end

    art:SetPoint("CENTER")
    local h = tog:GetHeight() or 24
    art:SetSize(h * 2, h)
    local function paint()
        local point = tog.knob:GetPoint(1)
        art:SetTexture(KTEX .. (point == "RIGHT" and "kit_toggle_on" or "kit_toggle_off"))
    end
    paint()
    -- Runs after the builder's own click handler, which has moved the knob.
    tog:HookScript("OnClick", paint)
    tog:HookScript("OnShow", paint)
end

local styles = {}

-- ── Rows (rebuilt on every tab switch, so they only ever need styling) ──────

function styles.toggle(row, on)
    if not on then return end
    local tog = row.toggle
    if Kit() then
        KitToggle(tog)
    else
        Pillify(tog, tog.fill, 1)
        RoundKnob(tog, tog.knob)
    end
    RoundMirror(row, row.bg, 6, 2, 6, 2)
end

function styles.dual(row, on)
    if not on then return end
    local kit = Kit()
    for _, child in ipairs({ row:GetChildren() }) do
        if child.fill and child.knob then
            if kit then
                KitToggle(child)
            else
                Pillify(child, child.fill, 1)
                RoundKnob(child, child.knob)
            end
        end
    end
    RoundMirror(row, row.bg, 6, 2, 6, 2)
end

function styles.slider(row, on)
    if not on then return end
    if Kit() then
        -- Groove, accent fill and knob from the kit; the fill width is still
        -- the builder's.
        row.track:SetTexture(KTEX .. "kit_slider_track")
        row.track:SetVertexColor(1, 1, 1, 1)
        row.track:SetHeight(8)
        row.fill:SetTexture(KTEX .. "kit_slider_fill")
        row.fill:SetVertexColor(KitAccent())
        row.fill:SetHeight(6)
        local thumb = row.slider:GetThumbTexture()
        if thumb then
            thumb:SetTexture(KTEX .. "kit_slider_thumb")
            thumb:SetSize(16, 16)
            thumb:SetVertexColor(1, 1, 1, 1)
        end
        RoundMirror(row, row.bg, 6, 2, 6, 2)
        return
    end
    -- A heavier, rounded track; the fill width is still the builder's.
    row.track:SetHeight(4)
    row.fill:SetHeight(4)
    local function endCap(point, color)
        local t = row:CreateTexture(nil, "ARTWORK", nil, 2)
        t:SetTexture(Nova.DISC)
        t:SetSize(4, 4)
        t:SetPoint("CENTER", row.track, point, 0, 0)
        t:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
        return t
    end
    local th = P.SLIDER_THUMB
    endCap("LEFT", { th.r, th.g, th.b, 1 })
    -- The track is painted with SetColorTexture, which a vertex-colour
    -- read does not see (it answers white); take the palette's value.
    local st = P.SLIDER_TRACK
    endCap("RIGHT", { st[1], st[2], st[3], st[4] or 1 })
    -- White round thumb with an accent halo.
    local thumb = row.slider:GetThumbTexture()
    if thumb then
        thumb:SetTexture(Nova.DISC)
        thumb:SetSize(14, 14)
        thumb:SetVertexColor(1, 1, 1, 1)
        local halo = row.slider:CreateTexture(nil, "ARTWORK")
        halo:SetTexture(Nova.DISC)
        halo:SetSize(22, 22)
        halo:SetPoint("CENTER", thumb, "CENTER")
        halo:SetVertexColor(th.r, th.g, th.b, 0.28)
    end
    RoundMirror(row, row.bg, 6, 2, 6, 2)
end

function styles.dropdown(row, on)
    if not on then return end
    local dd = row.dropdown
    ClearBorderWhileNova(dd)
    if Kit() then
        -- The field artwork carries its own chevron, so the text arrow goes.
        if dd.fill then dd.fill:SetAlpha(0) end
        KitStrip(dd, "_kitField", "kit_dropdown", "BACKGROUND", 1, 0, 0, dd:GetHeight() or 28)
        if dd.arrow then dd.arrow:SetAlpha(0) end
    else
        RoundMirror(dd, dd.fill, 0, 0, 0, 0)
        if dd.arrow then dd.arrow:SetTextColor(P.TEXT_SECONDARY[1], P.TEXT_SECONDARY[2], P.TEXT_SECONDARY[3], 1) end
    end
    if dd.menu then
        dd.menu._novaWhen = Shaped
        dd.menu._novaKit = Kit
        Nova:Glass(dd.menu)
    end
    RoundMirror(row, row.bg, 6, 2, 6, 2)
end

function styles.color(row, on)
    if not on then return end
    local sw = row.swatch
    -- Round swatch: a ring, a light plate (so dark and translucent colours
    -- still read) and the colour itself, all discs. The backdrop that held
    -- the colour goes clear; its colour is caught on the way in.
    local ring = sw:CreateTexture(nil, "BACKGROUND", nil, -2)
    ring:SetTexture(Nova.DISC)
    ring:SetPoint("CENTER")
    ring:SetSize(28, 28)
    local ringTint = IsLight() and 0 or 1
    ring:SetVertexColor(ringTint, ringTint, ringTint, 0.18)
    local plate = sw:CreateTexture(nil, "BACKGROUND", nil, -1)
    plate:SetTexture(Nova.DISC)
    plate:SetPoint("CENTER")
    plate:SetSize(24, 24)
    plate:SetVertexColor(0.66, 0.67, 0.70, 1)
    local dot = sw:CreateTexture(nil, "ARTWORK")
    dot:SetTexture(Nova.DISC)
    dot:SetPoint("CENTER")
    dot:SetSize(24, 24)
    if row.swatchPlate then row.swatchPlate:SetAlpha(0) end

    local r, g, b, a = sw:GetBackdropColor()
    dot:SetVertexColor(r or 1, g or 1, b or 1, a or 1)
    hooksecurefunc(sw, "SetBackdropColor", function(self, cr, cg, cb, ca)
        if self._novaBusy then return end
        dot:SetVertexColor(cr or 1, cg or 1, cb or 1, ca or 1)
        self._novaBusy = true
        self:SetBackdropColor(0, 0, 0, 0)
        self._novaBusy = false
    end)
    sw._novaBusy = true
    sw:SetBackdropColor(0, 0, 0, 0)
    sw._novaBusy = false
    -- The hover edge colour lights the ring instead of a square border.
    hooksecurefunc(sw, "SetBackdropBorderColor", function(self, cr, cg, cb, ca)
        if self._novaBusy2 then return end
        ring:SetVertexColor(cr or 1, cg or 1, cb or 1, math.max(0.18, (ca or 1) * 0.6))
        self._novaBusy2 = true
        self:SetBackdropBorderColor(0, 0, 0, 0)
        self._novaBusy2 = false
    end)
    sw._novaBusy2 = true
    sw:SetBackdropBorderColor(0, 0, 0, 0)
    sw._novaBusy2 = false
    RoundMirror(row, row.bg, 6, 2, 6, 2)
end

function styles.section(header, on)
    if not on then return end
    -- A rounded card in place of the boxed strip with its accent stripes.
    if header.bg then header.bg:SetAlpha(0) end
    if header.bgGrad then header.bgGrad:SetAlpha(0) end
    if header.border then header.border:SetAlpha(0) end
    for _, k in ipairs({ "accentTop", "accentBot", "accentLeft" }) do
        if header[k] then header[k]:SetAlpha(0) end
    end
    if Kit() then
        -- The section-header artwork; it rests a little transparent and
        -- comes up fully under the mouse (vertex colours cannot go above 1).
        local strip = KitStrip(header, "_kitStrip", "kit_section", "BACKGROUND", 2, 6, -6, 32)
        Nova.ThreeColor(strip, 1, 1, 1, 0.85)
        header:HookScript("OnEnter", function() Nova.ThreeColor(strip, 1, 1, 1, 1) end)
        header:HookScript("OnLeave", function() Nova.ThreeColor(strip, 1, 1, 1, 0.85) end)
        local dot = header:CreateTexture(nil, "ARTWORK")
        dot:SetTexture(Nova.DISC)
        dot:SetSize(6, 6)
        dot:SetPoint("LEFT", header, "LEFT", 20, 0)
        dot:SetVertexColor(KitAccent())
        if header.text then
            header.text:SetPoint("LEFT", 34, 0)
            header.text:SetShadowOffset(0, 0)
        end
        return
    end
    local card = Nova.NewRound(header, "BACKGROUND", 2, 6, 3, 6, 3)
    -- Lift on dark themes, shade on the light one.
    local tint = IsLight() and 0 or 1
    Nova.RoundColor(card, tint, tint, tint, IsLight() and 0.05 or 0.045)
    header:HookScript("OnEnter", function() Nova.RoundColor(card, tint, tint, tint, IsLight() and 0.08 or 0.075) end)
    header:HookScript("OnLeave", function() Nova.RoundColor(card, tint, tint, tint, IsLight() and 0.05 or 0.045) end)
    -- Accent dot ahead of the title.
    local dot = header:CreateTexture(nil, "ARTWORK")
    dot:SetTexture(Nova.DISC)
    dot:SetSize(6, 6)
    dot:SetPoint("LEFT", header, "LEFT", 20, 0)
    dot:SetVertexColor(P.ACCENT.r, P.ACCENT.g, P.ACCENT.b, 1)
    if header.text then
        header.text:SetPoint("LEFT", 34, 0)
        header.text:SetShadowOffset(0, 0)
    end
end

-- Selectable preview cards (skin picker, setup wizard). Kit only: the card
-- artwork, the selected one with its cyan edge. StyleCard repaints the flat
-- fill on every state change; that call is the cue to swap the artwork.
function styles.card(card, on)
    if not (on and Kit()) or card._kitCard then return end
    local o = Nova.NewNine(card, "kit_card", "BACKGROUND", 1)
    Nova.NineSpan(o, card, 10)
    Nova.NineShown(o, true)
    card._kitCard = o
    for _, k in ipairs({ "fill", "halo", "sheen", "stripe" }) do
        if card[k] then card[k]:SetAlpha(0) end
    end
    ClearBorderWhileNova(card)
    local function paint()
        Nova.NineFile(o, card._selected and "kit_card_sel" or "kit_card")
        Nova.NineAlpha(o, (card._selected or card:IsMouseOver()) and 1 or 0.8)
    end
    hooksecurefunc(card.fill, "SetVertexColor", paint)
    paint()
end

-- ── Navigation (persistent buttons, restyled on every tab switch) ───────────

function styles.nav(panel, on)
    local kit = on and Kit()
    for i, btn in ipairs(panel.navBtns or {}) do
        -- Kit: the selected entry wears the navigation artwork (with its own
        -- cyan mark); the others show only the builder's hover tint, rounded.
        local selected = (i == panel.selectedTab)
        if kit and selected then
            KitStrip(btn, "_kitSel", "kit_navsel", "BACKGROUND", 2, 0, 0, btn:GetHeight() or 30)
        elseif btn._kitSel then
            Nova.ThreeShown(btn._kitSel, false)
        end
        if not btn._novaSel and on then
            btn._novaSel = Nova.NewRound(btn, "BACKGROUND", 1, 0, 2, 0, 2)
            Nova.RoundColor(btn._novaSel, 0, 0, 0, 0)
            -- Hover colours from the builder reach the rounded copy.
            hooksecurefunc(btn.bg, "SetVertexColor", function(_, r, g, b, a)
                if btn._novaSel and Shaped() and not btn._novaSelected then
                    Nova.RoundColor(btn._novaSel, r, g, b, a)
                end
            end)
        end
        local selected = (i == panel.selectedTab)
        btn._novaSelected = selected
        if btn._novaSel then
            Nova.RoundShown(btn._novaSel, on)
            if on then
                btn.bg:SetAlpha(0)
                btn.accent:Hide()
                if selected and kit then
                    Nova.RoundColor(btn._novaSel, 0, 0, 0, 0)
                elseif selected then
                    Nova.RoundColor(btn._novaSel, P.ACCENT.r, P.ACCENT.g, P.ACCENT.b, 0.16)
                else
                    Nova.RoundColor(btn._novaSel, 0, 0, 0, 0)
                end
            else
                btn.bg:SetAlpha(1)
            end
        end
    end
end

-- ── The dialog itself (persistent; styled and un-styled with the theme) ─────

local ORIG = {}

function styles.panel(panel, on)
    -- Glass pane. Its colour is whatever the theme sets on the backdrop.
    -- Under the kit it is the window artwork instead.
    panel._novaWhen = Shaped
    panel._novaKit = Kit
    Nova:Glass(panel, nil, "window")
    local kit = on and Kit()

    local tb = panel.titleBar
    if tb then
        if kit then
            local h = math.min(40, tb:GetHeight() or 32)
            local o = tb._kitTitle
            if not o then
                o = Nova.NewThree(tb, "kit_titlebar", "BACKGROUND", 1)
                tb._kitTitle = o
            end
            Nova.ThreeSpan(o, tb, 0, 0, h, "TOP")
            Nova.ThreeColor(o, 1, 1, 1, 1)
            Nova.ThreeShown(o, true)
        elseif tb._kitTitle then
            Nova.ThreeShown(tb._kitTitle, false)
        end
    end
    if tb and tb.brandTop and tb.title then
        -- The brand lettering of the logo (Constants C.BRAND): "EPIC" in
        -- gold, "DAMAGE" in the flame orange, "METER" in silver -- on every
        -- dark pane alike. The light pane takes deeper tones of the same,
        -- white lettering would vanish on it.
        local B, H = EDM.Constants.BRAND, EDM.Constants.BRAND_HEX
        if on and IsLight() then
            tb.brandTop:SetTextColor(0.72, 0.48, 0.04, 1)
            tb.title:SetText("|cffc94a10DAMAGE|r |cff1d2433METER|r")
            tb.title:SetShadowOffset(0, 0)
        else
            tb.brandTop:SetTextColor(B.gold.r, B.gold.g, B.gold.b, 1)
            tb.title:SetText("|cff" .. H.orange .. "DAMAGE|r |cff" .. H.silver .. "METER|r")
            tb.title:SetShadowOffset(1, -1)
        end
    end

    -- One pane. The flat blocks every theme paints for the title strip, the
    -- sidebar and the content area are square, and their corners would
    -- stick out past the rounded glass -- so they go clear and the glass
    -- carries the theme's colour; the dividers still separate the areas.
    -- RecolorPanel repaints all of them before this runs, so turning the
    -- frame switch off brings each block back with the theme's colour.
    if on then
        if tb and tb.bg then tb.bg:SetAlpha(0) end
        if tb and tb.sheen then tb.sheen:SetAlpha(0) end
        if panel.sidebar and panel.sidebar.SetBackdropColor then panel.sidebar:SetBackdropColor(0, 0, 0, 0) end
        if panel.contentFrame and panel.contentFrame.SetBackdropColor then panel.contentFrame:SetBackdropColor(0, 0, 0, 0) end
    else
        if tb and tb.bg then tb.bg:SetAlpha(1) end
        if tb and tb.sheen then tb.sheen:SetAlpha(1) end
    end

    -- Pills for the dialog's buttons; under the kit the button artwork, the
    -- setup wizard as the amber primary button.
    for _, btn in ipairs({ panel.wizardBtn, panel.resetBtn, panel.reloadBtn }) do
        if btn and btn.fill then
            local primary = (btn == panel.wizardBtn)
            if kit then
                if btn._novaPill then Unpillify(btn, btn.fill) end
                btn.fill:SetAlpha(0)
                ClearBorderWhileNova(btn)
                local face = primary and "kit_button_on" or "kit_button"
                local o = KitStrip(btn, "_kitFace", face, "BACKGROUND", 1, 0, 0, btn:GetHeight() or 24)
                if not btn._kitHooked then
                    btn._kitHooked = true
                    btn:HookScript("OnEnter", function(b)
                        if b._kitFace and Kit() and b ~= panel.wizardBtn then b._kitFace.SetFile("kit_button_hover") end
                    end)
                    btn:HookScript("OnLeave", function(b)
                        if b._kitFace and Kit() and b ~= panel.wizardBtn then b._kitFace.SetFile("kit_button") end
                    end)
                end
                o.SetFile(face)
            elseif on then
                btn.fill:SetAlpha(1)
                if btn._kitFace then Nova.ThreeShown(btn._kitFace, false) end
                Pillify(btn, btn.fill, 1)
            else
                btn.fill:SetAlpha(1)
                if btn._kitFace then Nova.ThreeShown(btn._kitFace, false) end
                Unpillify(btn, btn.fill)
                -- Let the button paint its own resting border again.
                local leave = btn:GetScript("OnLeave")
                if leave then pcall(leave, btn) end
            end
        end
    end

    -- The tagline strip: plain text on the glass.
    if panel.taglineBar and panel.taglineBar.bg then
        panel.taglineBar.bg:SetAlpha(on and 0 or 1)
        if on and panel.taglineBar.text then
            panel.taglineBar.text:SetTextColor(P.TEXT_DIM[1], P.TEXT_DIM[2], P.TEXT_DIM[3], 1)
            panel.taglineBar.text:SetShadowOffset(0, 0)
        elseif panel.taglineBar.text then
            panel.taglineBar.text:SetShadowOffset(1, -1)
        end
    end

    -- Slim scrollbar: a thin rounded thumb, no arrow buttons (wheel and drag
    -- still scroll). Own pcall: scrollbar templates differ between clients.
    pcall(function()
        local sb = panel.scrollFrame and panel.scrollFrame.ScrollBar
        if not sb then return end
        local up = sb.ScrollUpButton or (sb.GetName and sb:GetName() and _G[sb:GetName() .. "ScrollUpButton"])
        local down = sb.ScrollDownButton or (sb.GetName and sb:GetName() and _G[sb:GetName() .. "ScrollDownButton"])
        local thumb = sb.ThumbTexture or (sb.GetThumbTexture and sb:GetThumbTexture())
        if not ORIG.thumb and thumb then
            ORIG.thumb = { tex = thumb:GetTexture(), w = thumb:GetWidth(), h = thumb:GetHeight() }
        end
        if on then
            if up then up:SetAlpha(0) end
            if down then down:SetAlpha(0) end
            -- Thumb and track in the theme's dim text colour, so they show
            -- on the light pane as well as the dark ones.
            local d = P.TEXT_DIM
            if not sb._novaTrack then
                local t = sb:CreateTexture(nil, "BACKGROUND")
                t:SetTexture(WHITE)
                t:SetPoint("TOP", sb, "TOP", 0, 0)
                t:SetPoint("BOTTOM", sb, "BOTTOM", 0, 0)
                t:SetWidth(4)
                sb._novaTrack = t
            end
            if kit then
                -- Groove and thumb artwork, a little wider to show their shape.
                if thumb then
                    thumb:SetTexture(KTEX .. "kit_scroll_thumb")
                    thumb:SetVertexColor(1, 1, 1, 1)
                    thumb:SetWidth(7)
                end
                sb._novaTrack:SetTexture(KTEX .. "kit_scroll_track")
                sb._novaTrack:SetVertexColor(1, 1, 1, 1)
                sb._novaTrack:SetWidth(7)
            else
                if thumb then
                    thumb:SetTexture(WHITE)
                    thumb:SetVertexColor(d[1], d[2], d[3], 0.55)
                    thumb:SetWidth(4)
                end
                sb._novaTrack:SetTexture(WHITE)
                sb._novaTrack:SetVertexColor(d[1], d[2], d[3], 0.12)
                sb._novaTrack:SetWidth(4)
            end
            sb._novaTrack:Show()
        else
            if up then up:SetAlpha(1) end
            if down then down:SetAlpha(1) end
            if thumb and ORIG.thumb then
                thumb:SetTexture(ORIG.thumb.tex)
                thumb:SetVertexColor(1, 1, 1, 1)
                if ORIG.thumb.w and ORIG.thumb.w > 0 then thumb:SetWidth(ORIG.thumb.w) end
            end
            if sb._novaTrack then sb._novaTrack:Hide() end
        end
    end)
end

-- ── Entry point ─────────────────────────────────────────────────────────────

function Config:_Style(kind, obj)
    local fn = styles[kind]
    if not (fn and obj) then return end
    local ok, err = pcall(fn, obj, Shaped())
    if not ok and EDM.Utils and EDM.Utils.LogError then
        EDM.Utils.LogError("CONFIG", "style " .. tostring(kind) .. ": " .. tostring(err))
    end
end
