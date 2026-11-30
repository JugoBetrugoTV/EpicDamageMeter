--[[
    EpicDamageMeter - Widgets
    Reusable UI widget components
]]

local ADDON_NAME, EDM = ...

EDM.Widgets = {}
local Widgets = EDM.Widgets
local Skins = EDM.Skins

-- Localize frequently used globals for performance
local pairs = pairs
local ipairs = ipairs
local CreateFrame = CreateFrame
local CreateColor = CreateColor
local GameTooltip = GameTooltip

-- Create a skinned frame with backdrop
function Widgets:CreateFrame(name, parent, template)
    local frame = CreateFrame("Frame", name, parent or UIParent, template or "BackdropTemplate")
    return frame
end

-- Create a title bar
function Widgets:CreateTitleBar(parent, title, height, skinName)
    local skin = Skins:Get(skinName)
    local titleBar = CreateFrame("Frame", nil, parent)
    titleBar:SetHeight(height or (skin and skin.titleBar.height) or 22)
    titleBar:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    titleBar:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)

    -- Background texture
    titleBar.texture = titleBar:CreateTexture(nil, "BACKGROUND")
    titleBar.texture:SetAllPoints()
    if skin and skin.titleBar then
        titleBar.texture:SetColorTexture(
            skin.titleBar.backgroundColor.r,
            skin.titleBar.backgroundColor.g,
            skin.titleBar.backgroundColor.b,
            skin.titleBar.backgroundColor.a
        )
    else
        titleBar.texture:SetColorTexture(0.1, 0.1, 0.15, 0.95)
    end

    -- Gradient overlay
    if skin and skin.titleBar.gradientStart then
        titleBar.gradient = titleBar:CreateTexture(nil, "ARTWORK")
        titleBar.gradient:SetAllPoints()
        titleBar.gradient:SetTexture("Interface\\Buttons\\WHITE8X8")
        EDM_SG(titleBar.gradient, "VERTICAL",
            skin.titleBar.gradientEnd.r, skin.titleBar.gradientEnd.g, skin.titleBar.gradientEnd.b, skin.titleBar.gradientEnd.a,
            skin.titleBar.gradientStart.r, skin.titleBar.gradientStart.g, skin.titleBar.gradientStart.b, skin.titleBar.gradientStart.a)
    end

    -- Title text
    titleBar.title = titleBar:CreateFontString(nil, "OVERLAY")
    titleBar.title:SetPoint("LEFT", titleBar, "LEFT", 8, 0)
    if skin and skin.titleBar then
        EDM_SF(titleBar.title, skin.titleBar.font, skin.titleBar.fontSize, skin.titleBar.fontFlags)
        titleBar.title:SetTextColor(
            skin.titleBar.fontColor.r,
            skin.titleBar.fontColor.g,
            skin.titleBar.fontColor.b,
            skin.titleBar.fontColor.a
        )
    else
        EDM_SF(titleBar.title, EDM_F(), 12, "OUTLINE")
        titleBar.title:SetTextColor(1, 1, 1, 1)
    end
    titleBar.title:SetText(title or "")

    -- Make draggable
    titleBar:EnableMouse(true)
    titleBar:RegisterForDrag("LeftButton")
    titleBar:SetScript("OnDragStart", function()
        if not EDM.db or not EDM.db.profile.locked then
            parent:StartMoving()
        end
    end)
    titleBar:SetScript("OnDragStop", function()
        parent:StopMovingOrSizing()
        if EDM.db then
            local point, _, _, x, y = parent:GetPoint()
            EDM.db.profile.window.point = point
            EDM.db.profile.window.x = x
            EDM.db.profile.window.y = y
        end
    end)

    return titleBar
end

-- Create close button
function Widgets:CreateCloseButton(parent, size, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(size or 16, size or 16)

    -- Custom close icon
    local tex = button:CreateTexture(nil, "ARTWORK")
    tex:SetSize((size or 16) - 4, (size or 16) - 4)
    tex:SetPoint("CENTER")
    tex:SetTexture("Interface\\AddOns\\EpicDamageMeter\\Textures\\icon_close")
    tex:SetVertexColor(0.85, 0.85, 0.85, 0.8)
    button._icon = tex

    local highlight = button:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 0.2, 0.2, 0.3)
    button:SetHighlightTexture(highlight)

    button:SetScript("OnEnter", function(btn) btn._icon:SetVertexColor(1, 0.35, 0.35, 1) end)
    button:SetScript("OnLeave", function(btn) btn._icon:SetVertexColor(0.85, 0.85, 0.85, 0.8) end)

    button:SetScript("OnClick", onClick or function()
        parent:Hide()
    end)

    return button
end

-- Create minimize button
function Widgets:CreateMinimizeButton(parent, size, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(size or 16, size or 16)

    local tex = button:CreateTexture(nil, "ARTWORK")
    tex:SetSize((size or 16) - 4, (size or 16) - 4)
    tex:SetPoint("CENTER")
    tex:SetTexture("Interface\\AddOns\\EpicDamageMeter\\Textures\\icon_minimize")
    tex:SetVertexColor(0.85, 0.85, 0.85, 0.8)
    button._icon = tex

    local highlight = button:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 0.2, 0.3)
    button:SetHighlightTexture(highlight)

    button:SetScript("OnEnter", function(btn) btn._icon:SetVertexColor(1, 0.9, 0.3, 1) end)
    button:SetScript("OnLeave", function(btn) btn._icon:SetVertexColor(0.85, 0.85, 0.85, 0.8) end)
    button:SetScript("OnClick", onClick)

    return button
end

-- Create settings button
function Widgets:CreateSettingsButton(parent, size, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(size or 16, size or 16)

    local tex = button:CreateTexture(nil, "ARTWORK")
    tex:SetSize((size or 16) - 4, (size or 16) - 4)
    tex:SetPoint("CENTER")
    tex:SetTexture("Interface\\AddOns\\EpicDamageMeter\\Textures\\btn_settings")
    tex:SetVertexColor(0.85, 0.85, 0.85, 0.8)
    button._icon = tex

    local highlight = button:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(0.2, 0.6, 1, 0.3)
    button:SetHighlightTexture(highlight)

    button:SetScript("OnEnter", function(btn) btn._icon:SetVertexColor(0.4, 0.75, 1, 1) end)
    button:SetScript("OnLeave", function(btn) btn._icon:SetVertexColor(0.85, 0.85, 0.85, 0.8) end)
    button:SetScript("OnClick", onClick)

    return button
end

-- Create reset button
function Widgets:CreateResetButton(parent, size, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(size or 16, size or 16)

    local tex = button:CreateTexture(nil, "ARTWORK")
    tex:SetSize((size or 16) - 4, (size or 16) - 4)
    tex:SetPoint("CENTER")
    tex:SetTexture("Interface\\AddOns\\EpicDamageMeter\\Textures\\icon_refresh")
    tex:SetVertexColor(0.85, 0.85, 0.85, 0.8)
    button._icon = tex

    local highlight = button:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(0.2, 1, 0.2, 0.3)
    button:SetHighlightTexture(highlight)

    button:SetScript("OnEnter", function(btn) btn._icon:SetVertexColor(0.3, 1, 0.3, 1) end)
    button:SetScript("OnLeave", function(btn) btn._icon:SetVertexColor(0.85, 0.85, 0.85, 0.8) end)
    button:SetScript("OnClick", onClick)

    return button
end

-- Create scroll frame
function Widgets:CreateScrollFrame(parent, skinName)
    local skin = Skins:Get(skinName)

    -- WoW 12.0: UIPanelScrollFrameTemplate deprecated, try with fallback
    local scrollOk, scrollFrame = pcall(function()
        return CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    end)
    if not scrollOk then
        scrollFrame = CreateFrame("ScrollFrame", nil, parent, "ScrollFrameTemplate")
    end
    scrollFrame:SetPoint("TOPLEFT", parent, "TOPLEFT", 4, -4)
    scrollFrame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -22, 4)

    local content = CreateFrame("Frame", nil, scrollFrame)
    content:SetSize(scrollFrame:GetWidth(), 1)
    scrollFrame:SetScrollChild(content)

    -- Style scrollbar
    local scrollBar = scrollFrame.ScrollBar
    if scrollBar and skin and skin.scrollbar then
        scrollBar:SetWidth(skin.scrollbar.width)
    end

    scrollFrame.content = content

    return scrollFrame
end

-- Create resize handle
function Widgets:CreateResizeHandle(parent, minWidth, minHeight, maxWidth, maxHeight)
    local handle = CreateFrame("Frame", nil, parent)
    handle:SetSize(14, 14)
    handle:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -1, 1)
    handle:EnableMouse(true)
    handle:SetFrameLevel(parent:GetFrameLevel() + 10)

    -- Custom grip dots (diagonal pattern)
    for i = 0, 2 do
        local dot = handle:CreateTexture(nil, "OVERLAY")
        dot:SetSize(2, 2)
        dot:SetPoint("BOTTOMRIGHT", -(i * 4) - 2, (i * 4) + 2)
        dot:SetColorTexture(0.35, 0.40, 0.50, 0.5)
        if i == 0 then
            local d2 = handle:CreateTexture(nil, "OVERLAY"); d2:SetSize(2, 2)
            d2:SetPoint("BOTTOMRIGHT", -2, 6); d2:SetColorTexture(0.35, 0.40, 0.50, 0.5)
            local d3 = handle:CreateTexture(nil, "OVERLAY"); d3:SetSize(2, 2)
            d3:SetPoint("BOTTOMRIGHT", -6, 2); d3:SetColorTexture(0.35, 0.40, 0.50, 0.5)
        end
    end

    handle:SetScript("OnMouseDown", function(self, button)
        if button == "LeftButton" and (not EDM.db or not EDM.db.profile.locked) then
            parent:StartSizing("BOTTOMRIGHT")
        end
    end)

    handle:SetScript("OnMouseUp", function(self, button)
        parent:StopMovingOrSizing()
        if EDM.db then
            EDM.db.profile.window.width = parent:GetWidth()
            EDM.db.profile.window.height = parent:GetHeight()
        end
        -- Refresh UI
        if EDM.UI then
            EDM.UI:Refresh()
        end
    end)

    -- Set resize bounds
    parent:SetResizeBounds(minWidth or 150, minHeight or 100, maxWidth or 800, maxHeight or 600)

    return handle
end

-- Create dropdown menu (WoW 12.0: custom implementation, UIDropDownMenu removed)
function Widgets:CreateDropdown(parent, width, items, onChange)
    local skin = Skins:Get()
    local buttonSettings = skin and skin.button or {}

    local dropdown = CreateFrame("Button", nil, parent, "BackdropTemplate")
    dropdown:SetSize(width or 120, 22)
    dropdown:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    dropdown:SetBackdropColor(0.1, 0.1, 0.15, 1)
    dropdown:SetBackdropBorderColor(0.3, 0.3, 0.4, 1)

    dropdown.text = dropdown:CreateFontString(nil, "OVERLAY")
    dropdown.text:SetPoint("LEFT", 6, 0)
    EDM_SF(dropdown.text, EDM_F(), 10, "")
    dropdown.text:SetTextColor(1, 1, 1, 1)

    dropdown.selectedValue = nil

    -- Build popup menu on click
    dropdown:SetScript("OnClick", function(self)
        if self.menu and self.menu:IsShown() then
            self.menu:Hide()
            return
        end
        if not self.menu then
            self.menu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
            self.menu:SetFrameStrata("FULLSCREEN_DIALOG")
            self.menu:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8X8",
                edgeFile = "Interface\\Buttons\\WHITE8X8",
                edgeSize = 1,
                insets = { left = 1, right = 1, top = 1, bottom = 1 },
            })
            self.menu:SetBackdropColor(0.08, 0.08, 0.12, 0.98)
            self.menu:SetBackdropBorderColor(0.3, 0.3, 0.4, 1)
            self.menu:EnableMouse(true)

            local yOff = -4
            for _, item in ipairs(items) do
                local btn = CreateFrame("Button", nil, self.menu)
                btn:SetSize((width or 120) - 8, 18)
                btn:SetPoint("TOPLEFT", 4, yOff)

                btn.bg = btn:CreateTexture(nil, "BACKGROUND")
                btn.bg:SetAllPoints()
                btn.bg:SetColorTexture(0.15, 0.15, 0.2, 0)

                btn.label = btn:CreateFontString(nil, "OVERLAY")
                btn.label:SetPoint("LEFT", 4, 0)
                EDM_SF(btn.label, EDM_F(), 10, "")
                btn.label:SetText(item.text)
                btn.label:SetTextColor(0.9, 0.9, 0.9, 1)

                btn:SetScript("OnEnter", function() btn.bg:SetColorTexture(0.25, 0.25, 0.35, 1) end)
                btn:SetScript("OnLeave", function() btn.bg:SetColorTexture(0.15, 0.15, 0.2, 0) end)
                btn:SetScript("OnClick", function()
                    dropdown.selectedValue = item.value
                    dropdown.text:SetText(item.text)
                    self.menu:Hide()
                    if onChange then onChange(item.value, item.text) end
                end)
                yOff = yOff - 20
            end
            self.menu:SetSize((width or 120), -yOff + 4)
        end
        self.menu:ClearAllPoints()
        self.menu:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -2)
        self.menu:Show()
    end)

    -- Set initial text
    if items and items[1] then
        dropdown.text:SetText(items[1].text)
        dropdown.selectedValue = items[1].value
    end

    return dropdown
end

-- Create icon with tooltip
function Widgets:CreateIcon(parent, size, texture, tooltipText)
    local icon = CreateFrame("Frame", nil, parent)
    icon:SetSize(size or 16, size or 16)

    local tex = icon:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints()
    tex:SetTexture(texture)
    icon.texture = tex

    if tooltipText then
        icon:EnableMouse(true)
        icon:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(tooltipText)
            GameTooltip:Show()
        end)
        icon:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)
    end

    return icon
end

-- Create status bar
function Widgets:CreateStatusBar(parent, width, height, skinName)
    local skin = Skins:Get(skinName)
    local barSettings = skin and skin.bar or {}

    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetSize(width or 200, height or (barSettings.height or 18))
    bar:SetStatusBarTexture(barSettings.texture or "Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)

    -- Background
    bar.bg = bar:CreateTexture(nil, "BACKGROUND")
    bar.bg:SetAllPoints()
    bar.bg:SetColorTexture(
        barSettings.backgroundColor and barSettings.backgroundColor.r or 0.1,
        barSettings.backgroundColor and barSettings.backgroundColor.g or 0.1,
        barSettings.backgroundColor and barSettings.backgroundColor.b or 0.1,
        barSettings.backgroundColor and barSettings.backgroundColor.a or 0.6
    )

    return bar
end

-- Create text button
function Widgets:CreateTextButton(parent, text, width, height, onClick, skinName)
    local skin = Skins:Get(skinName)
    local buttonSettings = skin and skin.button or {}

    local button = CreateFrame("Button", nil, parent, "BackdropTemplate")
    button:SetSize(width or 80, height or 22)

    button:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    button:SetBackdropColor(
        buttonSettings.backgroundColor and buttonSettings.backgroundColor.r or 0.15,
        buttonSettings.backgroundColor and buttonSettings.backgroundColor.g or 0.15,
        buttonSettings.backgroundColor and buttonSettings.backgroundColor.b or 0.2,
        buttonSettings.backgroundColor and buttonSettings.backgroundColor.a or 1
    )
    button:SetBackdropBorderColor(0.3, 0.3, 0.4, 1)

    button.text = button:CreateFontString(nil, "OVERLAY")
    button.text:SetPoint("CENTER")
    EDM_SF(button.text, 
        buttonSettings.font or EDM_F(),
        buttonSettings.fontSize or 10,
        buttonSettings.fontFlags or ""
    )
    button.text:SetText(text)
    button.text:SetTextColor(1, 1, 1, 1)

    button:SetScript("OnEnter", function(self)
        self:SetBackdropColor(
            buttonSettings.hoverColor and buttonSettings.hoverColor.r or 0.25,
            buttonSettings.hoverColor and buttonSettings.hoverColor.g or 0.25,
            buttonSettings.hoverColor and buttonSettings.hoverColor.b or 0.35,
            buttonSettings.hoverColor and buttonSettings.hoverColor.a or 1
        )
    end)

    button:SetScript("OnLeave", function(self)
        self:SetBackdropColor(
            buttonSettings.backgroundColor and buttonSettings.backgroundColor.r or 0.15,
            buttonSettings.backgroundColor and buttonSettings.backgroundColor.g or 0.15,
            buttonSettings.backgroundColor and buttonSettings.backgroundColor.b or 0.2,
            buttonSettings.backgroundColor and buttonSettings.backgroundColor.a or 1
        )
    end)

    button:SetScript("OnMouseDown", function(self)
        self:SetBackdropColor(
            buttonSettings.pressedColor and buttonSettings.pressedColor.r or 0.1,
            buttonSettings.pressedColor and buttonSettings.pressedColor.g or 0.1,
            buttonSettings.pressedColor and buttonSettings.pressedColor.b or 0.15,
            buttonSettings.pressedColor and buttonSettings.pressedColor.a or 1
        )
    end)

    button:SetScript("OnMouseUp", function(self)
        self:SetBackdropColor(
            buttonSettings.hoverColor and buttonSettings.hoverColor.r or 0.25,
            buttonSettings.hoverColor and buttonSettings.hoverColor.g or 0.25,
            buttonSettings.hoverColor and buttonSettings.hoverColor.b or 0.35,
            buttonSettings.hoverColor and buttonSettings.hoverColor.a or 1
        )
    end)

    button:SetScript("OnClick", onClick)

    return button
end

-- Create separator line
function Widgets:CreateSeparator(parent, width)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetSize(width or 100, 1)
    line:SetColorTexture(0.3, 0.3, 0.4, 0.8)
    return line
end

-- Create animated glow effect
function Widgets:CreateGlow(parent, color)
    local glow = parent:CreateTexture(nil, "BACKGROUND", nil, -1)
    glow:SetPoint("TOPLEFT", -4, 4)
    glow:SetPoint("BOTTOMRIGHT", 4, -4)
    glow:SetTexture("Interface\\Buttons\\WHITE8X8")
    glow:SetBlendMode("ADD")
    glow:SetVertexColor(color.r or 1, color.g or 1, color.b or 1, color.a or 0.3)
    glow:Hide()

    -- Animation group
    glow.animGroup = glow:CreateAnimationGroup()
    glow.animGroup:SetLooping("REPEAT")

    local fadeIn = glow.animGroup:CreateAnimation("Alpha")
    fadeIn:SetFromAlpha(0.1)
    fadeIn:SetToAlpha(0.4)
    fadeIn:SetDuration(0.5)
    fadeIn:SetOrder(1)

    local fadeOut = glow.animGroup:CreateAnimation("Alpha")
    fadeOut:SetFromAlpha(0.4)
    fadeOut:SetToAlpha(0.1)
    fadeOut:SetDuration(0.5)
    fadeOut:SetOrder(2)

    function glow:Start()
        self:Show()
        self.animGroup:Play()
    end

    function glow:Stop()
        self.animGroup:Stop()
        self:Hide()
    end

    return glow
end

-- ============================================================================
-- Stat Pill — vertical card showing a label, a big value, and an optional sub.
-- ============================================================================
-- Reusable variant of the Detail Window's header pill. Use anywhere a small
-- "headline number" needs to stand out.
--
-- opts = {
--   label   = "DAMAGE",                    -- small uppercase, top
--   value   = "157K",                      -- big number, middle
--   sub     = "21.4K DPS",                 -- optional, bottom, accent-tinted
--   accent  = { 1.00, 0.45, 0.45 },        -- top + bottom stripes, RGB
--   width   = 80,                          -- optional, default 80
--   height  = 60,                          -- optional, default 60
-- }
--
-- The returned frame exposes :SetValue(value, sub, isZero) so callers can
-- update the displayed values cheaply without rebuilding the pill. isZero
-- dims everything to make empty stats visually recede.
function Widgets:CreateStatPill(parent, opts)
    opts = opts or {}
    local accent = opts.accent or { 0.45, 0.65, 1.0 }

    local p = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    p:SetSize(opts.width or 80, opts.height or 60)
    p:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    p:SetBackdropColor(0.08, 0.08, 0.11, 0.92)
    p:SetBackdropBorderColor(0.18, 0.20, 0.28, 0.95)

    -- Bottom accent (thicker — anchors visual weight)
    p.accentBot = p:CreateTexture(nil, "ARTWORK", nil, 2)
    p.accentBot:SetHeight(2)
    p.accentBot:SetPoint("BOTTOMLEFT", 1, 1)
    p.accentBot:SetPoint("BOTTOMRIGHT", -1, 1)
    p.accentBot:SetColorTexture(accent[1], accent[2], accent[3], 0.85)

    -- Top accent (thin — symmetry / glow feel)
    p.accentTop = p:CreateTexture(nil, "ARTWORK", nil, 2)
    p.accentTop:SetHeight(1)
    p.accentTop:SetPoint("TOPLEFT", 1, -1)
    p.accentTop:SetPoint("TOPRIGHT", -1, -1)
    p.accentTop:SetColorTexture(accent[1], accent[2], accent[3], 0.55)

    -- Inner depth gradient — accent-tinted top fading to dark bottom.
    -- EDM_SG is a global gradient helper used across the addon.
    p.bgGrad = p:CreateTexture(nil, "BACKGROUND", nil, 1)
    p.bgGrad:SetPoint("TOPLEFT", 1, -1)
    p.bgGrad:SetPoint("BOTTOMRIGHT", -1, 1)
    p.bgGrad:SetTexture("Interface\\Buttons\\WHITE8X8")
    if _G.EDM_SG then
        EDM_SG(p.bgGrad, "VERTICAL",
            accent[1] * 0.12, accent[2] * 0.12, accent[3] * 0.12, 0.45,
            0.04, 0.04, 0.06, 0.30)
    else
        p.bgGrad:SetColorTexture(0.06, 0.06, 0.08, 0.4)
    end

    -- Label (small uppercase, top)
    p.label = p:CreateFontString(nil, "OVERLAY")
    p.label:SetPoint("TOP", 0, -4)
    p.label:SetPoint("LEFT", 2, 0)
    p.label:SetPoint("RIGHT", -2, 0)
    if _G.EDM_SF then
        EDM_SF(p.label, _G.EDM_F and EDM_F() or "Fonts\\ARIALN.TTF", 7, "")
    else
        p.label:SetFont("Fonts\\ARIALN.TTF", 8, "")
    end
    p.label:SetTextColor(0.62, 0.65, 0.72, 1)
    p.label:SetJustifyH("CENTER")
    p.label:SetWordWrap(false)
    p.label:SetText(opts.label or "")

    -- Value (big number, middle)
    p.value = p:CreateFontString(nil, "OVERLAY")
    p.value:SetPoint("TOP", p.label, "BOTTOM", 0, -3)
    if _G.EDM_SF then
        EDM_SF(p.value, _G.EDM_F and EDM_F() or "Fonts\\FRIZQT__.TTF", 13, "OUTLINE")
    else
        p.value:SetFont("Fonts\\FRIZQT__.TTF", 13, "OUTLINE")
    end
    p.value:SetTextColor(0.96, 0.97, 1.0, 1)
    p.value:SetShadowOffset(1, -1)
    p.value:SetShadowColor(0, 0, 0, 0.9)
    p.value:SetText(opts.value or "0")

    -- Sub (small, accent-tinted, bottom)
    p.sub = p:CreateFontString(nil, "OVERLAY")
    p.sub:SetPoint("BOTTOM", 0, 5)
    if _G.EDM_SF then
        EDM_SF(p.sub, _G.EDM_F and EDM_F() or "Fonts\\ARIALN.TTF", 8, "")
    else
        p.sub:SetFont("Fonts\\ARIALN.TTF", 8, "")
    end
    p.sub:SetTextColor(accent[1], accent[2], accent[3], 1)
    p.sub:SetText(opts.sub or "")

    p._accent = accent

    -- Update API. Cheap to call from a render tick.
    function p:SetValue(value, sub, isZero)
        self.value:SetText(value or "0")
        self.sub:SetText(sub or "")
        if isZero then
            self.value:SetTextColor(0.45, 0.48, 0.55, 1)
            self.sub:SetTextColor(0.38, 0.42, 0.48, 1)
            self.label:SetTextColor(0.42, 0.45, 0.52, 1)
            self:SetBackdropColor(0.05, 0.05, 0.07, 0.55)
            self:SetBackdropBorderColor(0.10, 0.12, 0.18, 0.50)
            if self.accentTop then self.accentTop:SetAlpha(0.15) end
            if self.accentBot then self.accentBot:SetAlpha(0.25) end
            if self.bgGrad   then self.bgGrad:SetAlpha(0.25) end
        else
            self.value:SetTextColor(0.96, 0.97, 1.0, 1)
            self.label:SetTextColor(0.62, 0.65, 0.72, 1)
            local a = self._accent
            self.sub:SetTextColor(a[1], a[2], a[3], 1)
            self:SetBackdropColor(0.08, 0.08, 0.11, 0.92)
            self:SetBackdropBorderColor(0.18, 0.20, 0.28, 0.95)
            if self.accentTop then self.accentTop:SetAlpha(1) end
            if self.accentBot then self.accentBot:SetAlpha(1) end
            if self.bgGrad   then self.bgGrad:SetAlpha(1) end
        end
    end

    return p
end

-- ============================================================================
-- Section Bar — horizontal header with pill-style accent stripes.
-- ============================================================================
-- Use as a section header in any list-style panel (Settings, About, etc.).
-- Looks like a flatter, wider sibling of CreateStatPill: same dark backdrop,
-- same top thin + bottom thick accent stripes, but the content area is a
-- single-line title + optional right-side meta text.
--
-- opts = {
--   text   = "Display Settings",
--   meta   = "5 options",      -- optional right-side label
--   accent = { 0.35, 0.65, 1.0 },
--   height = 32,               -- optional
-- }
--
-- Returned frame exposes :SetText, :SetMeta, :SetAccent for live updates.
function Widgets:CreateSectionBar(parent, opts)
    opts = opts or {}
    local accent = opts.accent or { 0.35, 0.65, 1.0 }
    local height = opts.height or 32

    local b = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    b:SetHeight(height)
    b:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    b:SetBackdropColor(0.08, 0.08, 0.11, 0.92)
    b:SetBackdropBorderColor(0.18, 0.20, 0.28, 0.95)

    b.accentBot = b:CreateTexture(nil, "ARTWORK", nil, 2)
    b.accentBot:SetHeight(2)
    b.accentBot:SetPoint("BOTTOMLEFT", 1, 1)
    b.accentBot:SetPoint("BOTTOMRIGHT", -1, 1)
    b.accentBot:SetColorTexture(accent[1], accent[2], accent[3], 0.85)

    b.accentTop = b:CreateTexture(nil, "ARTWORK", nil, 2)
    b.accentTop:SetHeight(1)
    b.accentTop:SetPoint("TOPLEFT", 1, -1)
    b.accentTop:SetPoint("TOPRIGHT", -1, -1)
    b.accentTop:SetColorTexture(accent[1], accent[2], accent[3], 0.55)

    -- Left-side accent column (3px) for extra visual anchor
    b.accentLeft = b:CreateTexture(nil, "ARTWORK", nil, 2)
    b.accentLeft:SetWidth(3)
    b.accentLeft:SetPoint("TOPLEFT", 1, -1)
    b.accentLeft:SetPoint("BOTTOMLEFT", 1, 1)
    b.accentLeft:SetColorTexture(accent[1], accent[2], accent[3], 0.65)

    b.bgGrad = b:CreateTexture(nil, "BACKGROUND", nil, 1)
    b.bgGrad:SetPoint("TOPLEFT", 1, -1)
    b.bgGrad:SetPoint("BOTTOMRIGHT", -1, 1)
    b.bgGrad:SetTexture("Interface\\Buttons\\WHITE8X8")
    if _G.EDM_SG then
        EDM_SG(b.bgGrad, "HORIZONTAL",
            accent[1] * 0.18, accent[2] * 0.18, accent[3] * 0.18, 0.50,
            0.04, 0.04, 0.06, 0.20)
    end

    b.text = b:CreateFontString(nil, "OVERLAY")
    b.text:SetPoint("LEFT", 12, 0)
    if _G.EDM_SF then
        EDM_SF(b.text, _G.EDM_F and EDM_F() or "Fonts\\FRIZQT__.TTF", 12, "OUTLINE")
    else
        b.text:SetFont("Fonts\\FRIZQT__.TTF", 12, "OUTLINE")
    end
    b.text:SetTextColor(0.96, 0.97, 1.0, 1)
    b.text:SetShadowOffset(1, -1)
    b.text:SetShadowColor(0, 0, 0, 0.85)
    b.text:SetText(opts.text or "")

    b.meta = b:CreateFontString(nil, "OVERLAY")
    b.meta:SetPoint("RIGHT", -12, 0)
    if _G.EDM_SF then
        EDM_SF(b.meta, _G.EDM_F and EDM_F() or "Fonts\\ARIALN.TTF", 9, "")
    else
        b.meta:SetFont("Fonts\\ARIALN.TTF", 9, "")
    end
    b.meta:SetTextColor(accent[1], accent[2], accent[3], 1)
    b.meta:SetText(opts.meta or "")

    b._accent = accent

    function b:SetText(txt)    self.text:SetText(txt or "") end
    function b:SetMeta(txt)    self.meta:SetText(txt or "") end
    function b:SetAccent(a)
        self._accent = a
        self.accentTop:SetColorTexture(a[1], a[2], a[3], 0.55)
        self.accentBot:SetColorTexture(a[1], a[2], a[3], 0.85)
        self.accentLeft:SetColorTexture(a[1], a[2], a[3], 0.65)
        self.meta:SetTextColor(a[1], a[2], a[3], 1)
    end

    return b
end
