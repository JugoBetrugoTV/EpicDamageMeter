--[[
    EpicDamageMeter – MainFrame
    Bar rendering, multi-instance windows, scroll, tooltips, bar pool.
    Retail path reads C_DamageMeter during combat; Classic uses Database.
]]

local ADDON_NAME, EDM = ...

EDM.UI = {}
local UI = EDM.UI
local Skins = EDM.Skins
local Utils = EDM.Utils
local C = EDM.Constants
local DB = EDM.Database
local LSM = LibStub("LibSharedMedia-3.0")

-- Localization helper: returns translated string or the key as fallback
local function L(key)
    local tbl = _G.EpicDamageMeter_Locale
    if tbl and tbl[key] then return tbl[key] end
    return nil
end

-- Instance management (multi-window support)
UI.instances = {}
UI.instanceCounter = 0

-- Clock mark for the footer timer. Drawn as a texture: the stopwatch glyph
-- it replaces is missing from the game fonts and rendered as an empty box.
UI.CLOCK_ICON = "|TInterface\\AddOns\\EpicDamageMeter\\Textures\\nova_clock:10:10:0:0:32:32:0:32:0:32:170:160:130|t"
UI.initialized = false

-- Spec-icon cache, keyed by plain GUID. The C_DamageMeter render path knows
-- each source's specIconID (live combat on Retail); we stash it here so the
-- database / Overall / historical render paths can show the same spec icon
-- instead of falling back to a generic class icon. PvP secret GUIDs are never
-- stored (we only cache plain keys).
UI._specIconCache = UI._specIconCache or {}



function UI:ResolveSpecIcon(actor)
    if not EDM.useMeterAPI or not actor then return nil end
    local guid = actor.guid
    if not guid or (issecretvalue and issecretvalue(guid)) then return nil end
    -- Local player: always resolve fresh from the spec API so a mid-session
    -- spec swap reflects immediately (cheap, and avoids a stale cache hit).
    if guid == UnitGUID("player") and GetSpecialization and GetSpecializationInfo then
        local idx = GetSpecialization()
        if idx then
            local _, _, _, icon = GetSpecializationInfo(idx)
            if icon and icon > 0 then return icon end
        end
    end
    -- Other actors: use the spec icon cached from the C_DamageMeter render path.
    return self._specIconCache[guid]
end

-- Toggle the #1 "top rank" gold edge accent on a bar. Theme-safe: it only
-- shows/hides the dedicated accent texture, never touches themed colors.
-- Respects the bars.highlightTopRank setting (default on). Also drives the
-- subtle pulse loop on that accent (bars.pulseTopRank, default on).
function UI:ApplyTopRank(bar, rank)
    if not bar or not bar._rankAccent then return end
    local barsDB = (EDM.db and EDM.db.profile.bars) or {}
    local enabled = barsDB.highlightTopRank ~= false
    local isTop = enabled and rank == 1
    bar._rankAccent:SetShown(isTop)
    -- Gentle alpha pulse on the #1 accent (created lazily on first use).
    local pulse = isTop and (barsDB.pulseTopRank ~= false)
    if pulse then
        if not bar._rankPulseAG then
            local ag = bar._rankAccent:CreateAnimationGroup()
            ag:SetLooping("BOUNCE")
            local a = ag:CreateAnimation("Alpha")
            a:SetFromAlpha(1.0)
            a:SetToAlpha(0.35)
            a:SetDuration(0.85)
            a:SetSmoothing("IN_OUT")
            bar._rankPulseAG = ag
        end
        if not bar._rankPulseAG:IsPlaying() then bar._rankPulseAG:Play() end
    elseif bar._rankPulseAG and bar._rankPulseAG:IsPlaying() then
        bar._rankPulseAG:Stop()
        bar._rankAccent:SetAlpha(1)
    end
end

-- Compute and apply a bar's background. Centralizes the look so both render
-- paths (database + C_DamageMeter) stay identical:
--   • dark base, or a subtle class-color tint when classColorBackground is on
--   • zebra striping: alternating rows lifted slightly for readability
--   • self-highlight for the local player
-- r,g,b are the actor's class color (may be nil for unknown class).
function UI:ApplyBarBackground(bar, r, g, b, rank, isPlayer)
    if not bar or not bar.bg then return end
    local barsDB    = (EDM.db and EDM.db.profile.bars) or {}
    local colorsDB  = (EDM.db and EDM.db.profile.colors) or {}
    local displayDB = (EDM.db and EDM.db.profile.display) or {}

    local cr, cg, cb, ca
    if (barsDB.classColorBackground or colorsDB.classColorBackground) and r then
        -- Subtle class tint — brighter than the old flat 0.15 so it reads as color.
        cr, cg, cb, ca = r * 0.22, g * 0.22, b * 0.22, 0.88
    else
        local bg = barsDB.barBackgroundColor or {r = 0.05, g = 0.05, b = 0.06, a = 0.90}
        cr, cg, cb, ca = bg.r, bg.g, bg.b, bg.a or 0.90
    end

    -- Zebra: lift even rows a touch (default on).
    if barsDB.zebraStripes ~= false and (rank % 2) == 0 then
        cr, cg, cb = cr + 0.035, cg + 0.035, cb + 0.045
    end

    -- Self-highlight on top.
    if displayDB.highlightSelf and isPlayer then
        local hlc = colorsDB.selfHighlightColor or {r = 1, g = 1, b = 1, a = 0.15}
        cr = math.min(1, cr + hlc.r * (hlc.a or 0.15))
        cg = math.min(1, cg + hlc.g * (hlc.a or 0.15))
        cb = math.min(1, cb + hlc.b * (hlc.a or 0.15))
    end

    bar.bg:SetColorTexture(cr, cg, cb, ca)
end

-- Bar pool for efficient reuse
UI.barPool = {}

-- Graph data feed (set by tracker each update cycle, read by Graph:Update)
UI._graphDPS = 0
UI._graphHPS = 0

-- Cached font settings (updated by ApplySettings, applied to every bar on activation)
UI._fontCache = nil  -- { path, size, valueSize, flags }

local DEFAULT_FONT_PATH = "Fonts\\FRIZQT__.TTF"

-- Forward declaration (defined after SpellTooltip, used in SetBarData and GetTooltipSpells)
local ResolveCastSpells

-- Look up a cast count as display text WITHOUT indexing the table with a secret
-- key. spellId from C_DamageMeter can be a SecretValue in PvP, and indexing ANY
-- table with a secret key throws "attempted to index a table that cannot be
-- indexed with secret keys". Returns "" when the id is missing or secret.
-- Defined here (not after ResolveCastSpells) because SetBarData — which runs
-- earlier in the file — calls it; a `local function` later would be invisible.
local function CastCountText(castSpells, spellId)
    if not spellId or not castSpells then return "" end
    if issecretvalue and issecretvalue(spellId) then return "" end
    local entry = castSpells[spellId]
    if entry and entry.count then return tostring(entry.count) end
    return ""
end

-- Pick a fallback that can render the active addon locale's glyphs.
-- This is what we hand to SetFont when LSM/profile-supplied fonts fail
-- to load — important because users running a German client with the
-- addon set to ruRU/zhTW would otherwise see boxes everywhere.
local function LocaleFallbackFont()
    if EDM.GetLocaleFont then
        local p = EDM.GetLocaleFont()
        if type(p) == "string" and p ~= "" then return p end
    end
    return DEFAULT_FONT_PATH
end

-- Delegate to shared Utils.SafeSetFont (see Utils.lua)
local function SafeSetFont(fs, path, size, flags)
    Utils.SafeSetFont(fs, path, size, flags)
end

-- Apply cached font to a bar (called when bar is activated from pool or newly created)
local function ApplyBarFont(bar)
    local fc = UI._fontCache
    if not fc then return end
    local path, sz, vsz, flags = fc.path, fc.size, fc.valueSize, fc.flags
    local fallback = LocaleFallbackFont()
    -- If the active addon locale is one that needs a non-Latin font
    -- (Cyrillic/CJK) and a suitable font was actually found on disk,
    -- override the skin/profile font choice — otherwise users see
    -- box-glyphs because the skin font is FRIZQT__.TTF (Latin only).
    if fallback ~= "Fonts\\FRIZQT__.TTF" and fallback ~= path then
        path = fallback
    end
    SafeSetFont(bar.nameText,  path, sz,     flags)
    SafeSetFont(bar.valueText, path, vsz,    flags)
    SafeSetFont(bar.rankText,  path, sz - 2, flags)
end

-- Walk every fontstring on every active instance frame and re-set its
-- font with the current locale-appropriate path. Called by the Language
-- dropdown setter so users who switch to ruRU/zhTW don't see boxes.
function UI:RefreshLocaleFonts()
    local f = LocaleFallbackFont()
    -- Re-apply to bar pool (active + idle) so glyphs render
    if UI._fontCache then UI._fontCache.path = f end
    -- Walk active bars on every instance
    for _, inst in pairs(UI.instances) do
        if inst.bars then
            for _, bar in pairs(inst.bars) do
                if bar then ApplyBarFont(bar) end
            end
        end
        -- Header/title/status texts
        local fields = { "titleText", "statusBar" }
        if inst.titleText then
            local _, sz, fl = inst.titleText:GetFont()
            pcall(inst.titleText.SetFont, inst.titleText, f, sz or 10, fl or "OUTLINE")
        end
        if inst.modeBtn and inst.modeBtn.text then
            local _, sz, fl = inst.modeBtn.text:GetFont()
            pcall(inst.modeBtn.text.SetFont, inst.modeBtn.text, f, sz or 9, fl or "OUTLINE")
        end
        if inst.segmentBtn and inst.segmentBtn.text then
            local _, sz, fl = inst.segmentBtn.text:GetFont()
            pcall(inst.segmentBtn.text.SetFont, inst.segmentBtn.text, f, sz or 9, fl or "OUTLINE")
        end
        if inst.statusBar then
            for _, key in ipairs({ "playerInfo", "time", "total" }) do
                local fs = inst.statusBar[key]
                if fs and fs.GetFont then
                    local _, sz, fl = fs:GetFont()
                    pcall(fs.SetFont, fs, f, sz or 8, fl or "OUTLINE")
                end
            end
        end
    end
end

-- Helper to count instances (# operator doesn't work on sparse tables)
function UI:GetInstanceCount()
    local count = 0
    for _ in pairs(self.instances) do
        count = count + 1
    end
    return count
end

--- Instance class (each window is an instance) ---

local Instance = {}
Instance.__index = Instance

function Instance:New(id, mode, parent)
    local self = setmetatable({}, Instance)

    self.id = id
    self.mode = mode or C.DISPLAY_MODE.DAMAGE_DONE
    self.showEnemies = false    -- PvP toggle: show enemy data via EnemyDamageTaken
    self.segment = C.SEGMENT_TYPE.CURRENT
    self.segmentIndex = 0       -- 0=Current, -1=Overall, 1..N=past fights
    self.blzSessionId = nil     -- Blizzard session ID for expired sessions
    self.bars = {}
    self.barCount = 0
    self.scrollOffset = 0
    self.lastUpdate = 0
    self.isUpdating = false
    self.selectedActor = nil

    -- Create the window frame
    self:CreateFrame(parent)

    return self
end

function Instance:CreateFrame(parent)
    local db = EDM.db and EDM.db.profile or C.DEFAULT_SETTINGS.profile

    -- Get per-character position if available
    local charKey = UnitName("player") .. "-" .. GetRealmName()
    -- SavePosition writes geometry to two places: the per-character store and
    -- the profile. Size already read both (see ApplySettings), position only
    -- ever read the per-character one -- so if that store came back empty the
    -- window was rebuilt centred even though the profile still knew where it
    -- belonged. Both are read here now, per-character first because it is the
    -- more specific of the two.
    local charWindows = EDM.db and EDM.db.char and EDM.db.char.windows
    local profWindows = EDM.db and EDM.db.profile and EDM.db.profile._windows
    local charSettings = (charWindows and charWindows[self.id])
        or (profWindows and profWindows[self.id])

    -- UserConfig.lua wins over both. It is an addon file, so it is read at
    -- every start even on a client that never restores saved variables --
    -- which is the only way to pin a position there. Applies to the first
    -- window only; further windows keep the normal behaviour.
    local pinned = EDM.UserConfig and EDM.UserConfig.window
    if pinned and self.id == 1 then
        charSettings = pinned
    end

    -- Calculate position offset for new windows
    local offsetX = (self.id - 1) * 20
    local offsetY = (self.id - 1) * -20

    -- Main frame
    self.frame = CreateFrame("Frame", "EDMInstance" .. self.id, parent or UIParent, "BackdropTemplate")
    self.frame:SetSize(charSettings and charSettings.width or db.window.width or 300, charSettings and charSettings.height or db.window.height or 200)

    if charSettings and charSettings.point then
        self.frame:SetPoint(charSettings.point, UIParent, charSettings.relPoint or charSettings.point, charSettings.x or 0, charSettings.y or 0)
        self._placedBy = "restore"
        -- What the read actually produced, kept so the diagnostic can compare
        -- it against where the frame ends up. Saving works and the database
        -- loads, yet the window still appears centred -- so the question is
        -- whether the restore finds nothing, or finds it and something moves
        -- the frame afterwards.
        self._geomRead = charSettings.point
    else
        -- Default placement. Saving THIS over a stored position is how the
        -- stored one got destroyed: if the restore above failed for any
        -- reason, the window was centred here and the next save wrote that
        -- centre back over the good entry. The saved file gave it away -- it
        -- held point "CENTER" with y = -0, and -0 can only come from the
        -- (id - 1) * -20 on the line below.
        self.frame:SetPoint("CENTER", UIParent, "CENTER", offsetX, offsetY)
        self._placedBy = "default"
        self._geomRead = "none"
    end

    -- Restore persisted window-group snap set (see UI/WindowGroup.lua)
    if charSettings and charSettings.snap then
        self.snap = {}
        for _, otherId in ipairs(charSettings.snap) do
            self.snap[otherId] = true
        end
    end
    -- Restore persisted lock-button position (within-frame offset)
    if charSettings and type(charSettings.lockPos) == "table" then
        self.lockPos = { x = charSettings.lockPos.x, y = charSettings.lockPos.y }
    end

    -- Apply saved scale: prefer per-character, fallback to profile, default 1.0
    local savedScale = (charSettings and charSettings.scale) or (db.window and db.window.scale) or 1.0
    self.frame:SetScale(savedScale)

    -- Take this frame out of the client's own layout management.
    --
    -- A frame the client considers "user placed" is stored in its layout
    -- cache (WTF/.../layout-local.txt) and repositioned from there at load,
    -- over whatever the addon set. Both systems then hold a position and the
    -- client's wins: the cache here read BOTTOMRIGHT -321/140 while the
    -- addon's saved variables held BOTTOMRIGHT -405.8/78.3. That is why the
    -- window appeared not to remember anything -- it remembered, and was
    -- then moved.
    --
    -- The reference meter does exactly this on every one of its windows
    -- (SetUserPlaced(false) + SetDontSavePosition(true)) for the same reason.
    -- Guarded because SetDontSavePosition does not exist on every client.
    if self.frame.SetUserPlaced then
        pcall(self.frame.SetUserPlaced, self.frame, false)
    end
    if self.frame.SetDontSavePosition then
        pcall(self.frame.SetDontSavePosition, self.frame, true)
    end

    self.frame:SetFrameStrata("MEDIUM")
    self.frame:SetFrameLevel(5 + self.id)
    self.frame:SetMovable(true)
    self.frame:SetResizable(true)
    self.frame:SetClampedToScreen(true)
    self.frame:EnableMouse(true)
    self.frame.instance = self

    -- Apply backdrop with refined edge
    self.frame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 }
    })
    -- Apply appearance from saved settings
    local bgColor = db.window.backgroundColor
    if db.window.showBackground and bgColor then
        self.frame:SetBackdropColor(bgColor.r, bgColor.g, bgColor.b, bgColor.a or 0.94)
    elseif not db.window.showBackground then
        self.frame:SetBackdropColor(0, 0, 0, 0)
    else
        self.frame:SetBackdropColor(0.03, 0.03, 0.05, 0.95)
    end

    local borderColor = db.window.borderColor
    if borderColor then
        self.frame:SetBackdropBorderColor(borderColor.r, borderColor.g, borderColor.b, borderColor.a or 1)
    else
        self.frame:SetBackdropBorderColor(0.15, 0.15, 0.20, 0.6)
    end

    -- Apply opacity
    self.frame:SetAlpha(db.window.opacity or 0.9)

    -- Create components
    self:CreateTitleBar()
    if (db.titleBar and db.titleBar.show == false) or (db.window and db.window.showTitle == false) then
        self.titleBar:Hide()
    end
    self:CreateToolbar()
    self:CreateContentArea()
    self:CreateStatusBar()
    self:CreateResizeHandle()

    -- Setup scripts
    self:SetupScripts()

    self.frame:Show()
end

-- Texture path for button icons
local BTN_ICON_PATH = "Interface\\AddOns\\EpicDamageMeter\\Textures\\"

-- Helper: create a polished icon button for the title bar
-- iconFile: optional TGA filename (without path) for icon mode
local function CreateTitleButton(parent, text, normalColor, hoverColor, w, iconFile)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(w or 22, 20)

    -- Hover background with rounded-feel gradient
    btn.bg = btn:CreateTexture(nil, "BACKGROUND")
    btn.bg:SetPoint("TOPLEFT", 2, -2)
    btn.bg:SetPoint("BOTTOMRIGHT", -2, 2)
    btn.bg:SetColorTexture(1, 1, 1, 0)

    -- Bottom highlight on hover (accent underline)
    btn.underline = btn:CreateTexture(nil, "ARTWORK")
    btn.underline:SetHeight(1)
    btn.underline:SetPoint("BOTTOMLEFT", 4, 2)
    btn.underline:SetPoint("BOTTOMRIGHT", -4, 2)
    btn.underline:SetColorTexture(hoverColor[1], hoverColor[2], hoverColor[3], 0)

    btn._normalColor = normalColor
    btn._hoverColor = hoverColor
    btn._hasIcon = (iconFile ~= nil)

    if iconFile then
        -- Icon mode: use custom texture
        btn.icon = btn:CreateTexture(nil, "OVERLAY")
        btn.icon:SetSize(14, 14)
        btn.icon:SetPoint("CENTER", 0, 0)
        btn.icon:SetTexture(BTN_ICON_PATH .. iconFile)
        btn.icon:SetVertexColor(normalColor[1], normalColor[2], normalColor[3], normalColor[4] or 0.7)

        -- Still create label but hide it (fallback if texture fails to load)
        btn.label = btn:CreateFontString(nil, "OVERLAY")
        SafeSetFont(btn.label, LocaleFallbackFont(), 11, "OUTLINE")
        btn.label:SetPoint("CENTER", 0, 0)
        btn.label:SetText(text)
        btn.label:SetTextColor(unpack(normalColor))
        btn.label:Hide()
    else
        -- Text mode (close button, etc.)
        btn.label = btn:CreateFontString(nil, "OVERLAY")
        SafeSetFont(btn.label, LocaleFallbackFont(), 11, "OUTLINE")
        btn.label:SetPoint("CENTER", 0, 0)
        btn.label:SetText(text)
        btn.label:SetTextColor(unpack(normalColor))
        btn.label:SetShadowOffset(1, -1)
        btn.label:SetShadowColor(0, 0, 0, 0.9)
    end

    btn:SetScript("OnEnter", function(b)
        if b._hasIcon and b.icon then
            b.icon:SetVertexColor(hoverColor[1], hoverColor[2], hoverColor[3], 1.0)
        end
        if b.label and b.label:IsShown() then
            b.label:SetTextColor(unpack(hoverColor))
        end
        b.bg:SetColorTexture(hoverColor[1], hoverColor[2], hoverColor[3], 0.10)
        b.underline:SetColorTexture(hoverColor[1], hoverColor[2], hoverColor[3], 0.6)
    end)
    btn:SetScript("OnLeave", function(b)
        if b._hasIcon and b.icon then
            b.icon:SetVertexColor(normalColor[1], normalColor[2], normalColor[3], normalColor[4] or 0.7)
        end
        if b.label and b.label:IsShown() then
            b.label:SetTextColor(unpack(normalColor))
        end
        b.bg:SetColorTexture(1, 1, 1, 0)
        b.underline:SetColorTexture(hoverColor[1], hoverColor[2], hoverColor[3], 0)
        GameTooltip:Hide()
    end)
    return btn
end

function Instance:CreateTitleBar()
    self.titleBar = CreateFrame("Frame", nil, self.frame)
    self.titleBar:SetHeight(24)
    self.titleBar:SetPoint("TOPLEFT", 0, 0)
    self.titleBar:SetPoint("TOPRIGHT", 0, 0)

    -- Gradient background
    self.titleBar.bg = self.titleBar:CreateTexture(nil, "BACKGROUND")
    self.titleBar.bg:SetAllPoints()
    self.titleBar.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(self.titleBar.bg, "VERTICAL", 0.12, 0.12, 0.16, 0.98, 0.05, 0.05, 0.07, 0.98)

    -- Accent line at very top (brand glow, 2px for visibility)
    self.titleBar.topAccent = self.titleBar:CreateTexture(nil, "OVERLAY")
    self.titleBar.topAccent:SetHeight(2)
    self.titleBar.topAccent:SetPoint("TOPLEFT", 0, 0)
    self.titleBar.topAccent:SetPoint("TOPRIGHT", 0, 0)
    self.titleBar.topAccent:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(self.titleBar.topAccent, "HORIZONTAL", 0.20, 0.50, 1.0, 0.6, 0.50, 0.30, 1.0, 0.3)

    -- Subtle glow beneath accent line
    self.titleBar.accentGlow = self.titleBar:CreateTexture(nil, "BORDER")
    self.titleBar.accentGlow:SetHeight(6)
    self.titleBar.accentGlow:SetPoint("TOPLEFT", 0, 0)
    self.titleBar.accentGlow:SetPoint("TOPRIGHT", 0, 0)
    self.titleBar.accentGlow:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(self.titleBar.accentGlow, "VERTICAL", 0.12, 0.12, 0.16, 0, 0.30, 0.50, 1.0, 0.08)

    -- Bottom separator with subtle gradient
    self.titleBar.border = self.titleBar:CreateTexture(nil, "ARTWORK")
    self.titleBar.border:SetHeight(1)
    self.titleBar.border:SetPoint("BOTTOMLEFT", 0, 0)
    self.titleBar.border:SetPoint("BOTTOMRIGHT", 0, 0)
    self.titleBar.border:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(self.titleBar.border, "HORIZONTAL", 0.25, 0.25, 0.30, 0.5, 0.10, 0.10, 0.14, 0.2)

    -- Brand emblem: the addon's app icon (Textures/logo_32), the same artwork
    -- as the minimap button and the settings header.
    self.titleBar.logo = CreateFrame("Frame", nil, self.titleBar)
    self.titleBar.logo:SetSize(18, 18)
    self.titleBar.logo:SetPoint("LEFT", 6, 0)
    self.titleBar.logo.art = self.titleBar.logo:CreateTexture(nil, "ARTWORK")
    self.titleBar.logo.art:SetAllPoints()
    self.titleBar.logo.art:SetTexture("Interface\\AddOns\\EpicDamageMeter\\Textures\\logo_32")

    -- Title text — now anchored to the right of the mini logo
    self.titleText = self.titleBar:CreateFontString(nil, "OVERLAY")
    self.titleText:SetPoint("LEFT", self.titleBar.logo, "RIGHT", 6, 0)
    SafeSetFont(self.titleText, LocaleFallbackFont(), 10, "OUTLINE")
    self.titleText:SetTextColor(0.85, 0.87, 0.92, 1)
    self.titleText:SetShadowOffset(1, -1)
    self.titleText:SetShadowColor(0, 0, 0, 0.9)
    self:UpdateTitle()

    -- Button colors (refined palette)
    local DIM    = {0.45, 0.45, 0.52, 1}
    local RED    = {1.0, 0.40, 0.40, 1}
    local GREEN  = {0.40, 0.90, 0.55, 1}
    local BLUE   = {0.45, 0.72, 1.0, 1}
    local PURPLE = {0.70, 0.55, 1.0, 1}
    local AMBER  = {1.0, 0.78, 0.35, 1}
    local CYAN   = {0.35, 0.85, 0.90, 1}

    -- Close (x) — rightmost, the same line-icon set as its neighbours
    self.closeBtn = CreateTitleButton(self.titleBar, "x", DIM, RED, 22, "icon_close")
    self.closeBtn:SetPoint("RIGHT", self.titleBar, "RIGHT", -2, 0)
    self.closeBtn:SetScript("OnClick", function()
        if UI:GetInstanceCount() > 1 then
            UI:DestroyInstance(self.id)
        else
            self.frame:Hide()
        end
    end)

    -- New window (+) — custom icon
    self.newWindowBtn = CreateTitleButton(self.titleBar, "+", DIM, GREEN, 22, "btn_newwindow")
    self.newWindowBtn:SetPoint("RIGHT", self.closeBtn, "LEFT", 0, 0)
    self.newWindowBtn:SetScript("OnClick", function() UI:CreateNewInstance() end)
    self.newWindowBtn:SetScript("OnEnter", function(btn)
        if btn._hasIcon and btn.icon then btn.icon:SetVertexColor(btn._hoverColor[1], btn._hoverColor[2], btn._hoverColor[3], 1.0) end
        btn.bg:SetColorTexture(btn._hoverColor[1], btn._hoverColor[2], btn._hoverColor[3], 0.10)
        btn.underline:SetColorTexture(btn._hoverColor[1], btn._hoverColor[2], btn._hoverColor[3], 0.6)
        GameTooltip:SetOwner(btn, "ANCHOR_TOP")
        GameTooltip:SetText(L("New Window") or "New Window")
        GameTooltip:Show()
    end)

    -- Settings — custom gear icon
    self.settingsBtn = CreateTitleButton(self.titleBar, "*", DIM, BLUE, 22, "btn_settings")
    self.settingsBtn:SetPoint("RIGHT", self.newWindowBtn, "LEFT", 0, 0)
    self.settingsBtn:SetScript("OnClick", function()
        if EDM.Config then
            EDM.Config:ShowQuickPanel()
        end
    end)
    self.settingsBtn:SetScript("OnEnter", function(btn)
        if btn._hasIcon and btn.icon then btn.icon:SetVertexColor(btn._hoverColor[1], btn._hoverColor[2], btn._hoverColor[3], 1.0) end
        btn.bg:SetColorTexture(btn._hoverColor[1], btn._hoverColor[2], btn._hoverColor[3], 0.10)
        btn.underline:SetColorTexture(btn._hoverColor[1], btn._hoverColor[2], btn._hoverColor[3], 0.6)
        GameTooltip:SetOwner(btn, "ANCHOR_TOP")
        GameTooltip:AddLine(L("Settings") or "Settings")
        GameTooltip:Show()
    end)

    -- Graph — custom chart icon
    self.graphBtn = CreateTitleButton(self.titleBar, "~", DIM, PURPLE, 22, "btn_graph")
    self.graphBtn:SetPoint("RIGHT", self.settingsBtn, "LEFT", 0, 0)
    self.graphBtn:SetScript("OnClick", function()
        if EDM.Graph then
            if not EDM.Graph.frame then EDM.Graph:Initialize(self.frame) end
            EDM.Graph:Toggle()
        end
    end)
    self.graphBtn:SetScript("OnEnter", function(btn)
        if btn._hasIcon and btn.icon then btn.icon:SetVertexColor(btn._hoverColor[1], btn._hoverColor[2], btn._hoverColor[3], 1.0) end
        btn.bg:SetColorTexture(btn._hoverColor[1], btn._hoverColor[2], btn._hoverColor[3], 0.10)
        btn.underline:SetColorTexture(btn._hoverColor[1], btn._hoverColor[2], btn._hoverColor[3], 0.6)
        GameTooltip:SetOwner(btn, "ANCHOR_TOP")
        GameTooltip:SetText(L("Graph") or "Graph")
        GameTooltip:Show()
    end)

    -- Reset — custom circular arrow icon
    self.resetBtn = CreateTitleButton(self.titleBar, "o", DIM, AMBER, 22, "btn_reset")
    self.resetBtn:SetPoint("RIGHT", self.graphBtn, "LEFT", 0, 0)
    self.resetBtn:SetScript("OnClick", function()
        -- Through the core, like the button in the settings: that also empties
        -- the game's own meter. Wiping only our data left the game's sessions
        -- alive, and the window filled up again from them on the next update,
        -- until a relog threw them away.
        if EDM.Core and EDM.Core.Reset then
            EDM.Core:Reset()
        elseif DB then
            DB:Reset()
        end
        Utils.Debug("Data reset")
    end)
    self.resetBtn:SetScript("OnEnter", function(btn)
        if btn._hasIcon and btn.icon then btn.icon:SetVertexColor(btn._hoverColor[1], btn._hoverColor[2], btn._hoverColor[3], 1.0) end
        btn.bg:SetColorTexture(btn._hoverColor[1], btn._hoverColor[2], btn._hoverColor[3], 0.10)
        btn.underline:SetColorTexture(btn._hoverColor[1], btn._hoverColor[2], btn._hoverColor[3], 0.6)
        GameTooltip:SetOwner(btn, "ANCHOR_TOP")
        GameTooltip:SetText(L("Reset Data") or "Reset Data")
        GameTooltip:Show()
    end)

    -- Report — custom speech bubble icon
    self.reportBtn = CreateTitleButton(self.titleBar, ">", DIM, CYAN, 22, "btn_report")
    self.reportBtn:SetPoint("RIGHT", self.resetBtn, "LEFT", 0, 0)
    self.reportBtn:SetScript("OnClick", function(btn)
        if EDM.Core then EDM.Core:ShowReportMenu(btn, self) end
    end)
    self.reportBtn:SetScript("OnEnter", function(btn)
        if btn._hasIcon and btn.icon then btn.icon:SetVertexColor(btn._hoverColor[1], btn._hoverColor[2], btn._hoverColor[3], 1.0) end
        btn.bg:SetColorTexture(btn._hoverColor[1], btn._hoverColor[2], btn._hoverColor[3], 0.10)
        btn.underline:SetColorTexture(btn._hoverColor[1], btn._hoverColor[2], btn._hoverColor[3], 0.6)
        GameTooltip:SetOwner(btn, "ANCHOR_TOP")
        GameTooltip:SetText(L("Report to Chat") or "Report to Chat")
        GameTooltip:Show()
    end)

    -- Store buttons array for ApplySettings resizing
    self.titleBar.buttons = {
        self.reportBtn, self.resetBtn, self.graphBtn, self.settingsBtn, self.newWindowBtn, self.closeBtn
    }
    -- Same order: the settings key of each button (titleBar.shownButtons).
    self.titleBar.buttonKeys = { "report", "reset", "graph", "settings", "newWindow", "close" }

    -- Draggable
    self.titleBar:EnableMouse(true)
    self.titleBar:RegisterForDrag("LeftButton")
    self.titleBar:SetScript("OnDragStart", function()
        if not (EDM.db and EDM.db.profile.locked) then
            self.frame:StartMoving()
        end
    end)
    self.titleBar:SetScript("OnDragStop", function()
        self.frame:StopMovingOrSizing()
        self._userPlaced = true
        self:SavePosition()
    end)
end

function Instance:CreateToolbar()
    self.toolbar = CreateFrame("Frame", nil, self.frame)
    self.toolbar:SetHeight(18)
    self.toolbar:SetPoint("TOPLEFT", self.titleBar, "BOTTOMLEFT", 0, 0)
    self.toolbar:SetPoint("TOPRIGHT", self.titleBar, "BOTTOMRIGHT", 0, 0)

    self.toolbar.bg = self.toolbar:CreateTexture(nil, "BACKGROUND")
    self.toolbar.bg:SetAllPoints()
    self.toolbar.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(self.toolbar.bg, "VERTICAL", 0.07, 0.07, 0.09, 0.94, 0.04, 0.04, 0.06, 0.94)

    -- Bottom separator with subtle gradient
    self.toolbar.sep = self.toolbar:CreateTexture(nil, "ARTWORK")
    self.toolbar.sep:SetHeight(1)
    self.toolbar.sep:SetPoint("BOTTOMLEFT", 0, 0)
    self.toolbar.sep:SetPoint("BOTTOMRIGHT", 0, 0)
    self.toolbar.sep:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(self.toolbar.sep, "HORIZONTAL", 0.20, 0.20, 0.25, 0.4, 0.08, 0.08, 0.12, 0.15)

    -- Mode selector — pill style with subtle bg on hover.
    -- Width auto-fits to the (potentially long) localised mode label
    -- via self:ResizeModeBtn() so German strings like "Verursachter Schaden"
    -- don't bleed into the Team toggle next to it.
    self.modeBtn = CreateFrame("Button", nil, self.toolbar)
    self.modeBtn:SetSize(90, 16)
    self.modeBtn:SetPoint("LEFT", 6, 0)

    -- The mode label is the most-clicked control in the window, so it keeps a
    -- faint resting pill: without it the label reads as static text and people
    -- never discover it is a button. Team/Segment stay flat until hover.
    self.modeBtn.bg = self.modeBtn:CreateTexture(nil, "BACKGROUND")
    self.modeBtn.bg:SetPoint("TOPLEFT", -2, 1)
    self.modeBtn.bg:SetPoint("BOTTOMRIGHT", 2, -1)
    self.modeBtn.bg:SetColorTexture(0.35, 0.65, 1, 0.06)

    -- Left accent bar — ties the mode label to the window's blue accent.
    self.modeBtn.accent = self.modeBtn:CreateTexture(nil, "ARTWORK")
    self.modeBtn.accent:SetSize(2, 11)
    self.modeBtn.accent:SetPoint("LEFT", -2, 0)
    self.modeBtn.accent:SetColorTexture(0.35, 0.65, 1, 0.75)

    self.modeBtn.text = self.modeBtn:CreateFontString(nil, "OVERLAY")
    SafeSetFont(self.modeBtn.text, LocaleFallbackFont(), 9, "OUTLINE")
    self.modeBtn.text:SetPoint("LEFT", 4, 0)
    self.modeBtn.text:SetTextColor(0.45, 0.72, 1, 1)
    self.modeBtn.text:SetShadowOffset(1, -1)
    self.modeBtn.text:SetShadowColor(0, 0, 0, 0.8)
    self.modeBtn.text:SetWordWrap(false)
    self.modeBtn.text:SetText(L(C.DISPLAY_MODE_NAMES[self.mode] or "Damage") or C.DISPLAY_MODE_NAMES[self.mode] or "Damage")

    -- Re-fit the mode button to its text width whenever the label changes.
    -- Stored as a method so CycleMode/SetMode can call it.
    self.ResizeModeBtn = function(inst)
        local w = (inst.modeBtn.text:GetStringWidth() or 60) + 12
        if w < 60 then w = 60 end
        if w > 220 then w = 220 end
        inst.modeBtn:SetWidth(w)
    end
    self:ResizeModeBtn()

    self.modeBtn:SetScript("OnClick", function(_, button)
        if button == "LeftButton" then
            self:CycleMode(1)
        else
            self:ShowModeMenu()
        end
    end)
    self.modeBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    self.modeBtn:SetScript("OnEnter", function(btn)
        btn.text:SetTextColor(0.65, 0.85, 1, 1)
        btn.bg:SetColorTexture(0.35, 0.65, 1, 0.10)
        GameTooltip:SetOwner(btn, "ANCHOR_TOP")
        GameTooltip:AddLine(L("Display Mode") or "Display Mode")
        GameTooltip:AddLine(L("Left-click: Next mode") or "Left-click: Next mode", 0.6, 0.6, 0.6)
        GameTooltip:AddLine(L("Right-click: Select mode") or "Right-click: Select mode", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    self.modeBtn:SetScript("OnLeave", function(btn)
        btn.text:SetTextColor(0.45, 0.72, 1, 1)
        btn.bg:SetColorTexture(0.35, 0.65, 1, 0.06)
        GameTooltip:Hide()
    end)

    -- Enemy toggle button (PvP: switch between Team and Enemy data)
    -- Only functional on Retail where C_DamageMeter provides EnemyDamageTaken
    self.enemyBtn = CreateFrame("Button", nil, self.toolbar)
    -- Same height as the mode and segment controls so the three sit on one
    -- optical line instead of stepping up and down.
    self.enemyBtn:SetSize(42, 16)
    -- 8px gap (was 3) so the Team/Enemy label doesn't visually fuse
    -- with the mode label when the latter is a long German string.
    self.enemyBtn:SetPoint("LEFT", self.modeBtn, "RIGHT", 8, 0)

    self.enemyBtn.bg = self.enemyBtn:CreateTexture(nil, "BACKGROUND")
    self.enemyBtn.bg:SetPoint("TOPLEFT", -1, 1)
    self.enemyBtn.bg:SetPoint("BOTTOMRIGHT", 1, -1)
    self.enemyBtn.bg:SetColorTexture(0, 0, 0, 0)

    self.enemyBtn.text = self.enemyBtn:CreateFontString(nil, "OVERLAY")
    SafeSetFont(self.enemyBtn.text, LocaleFallbackFont(), 9, "OUTLINE")
    self.enemyBtn.text:SetPoint("CENTER", 0, 0)
    self.enemyBtn.text:SetTextColor(0.55, 0.55, 0.60, 1)
    self.enemyBtn.text:SetShadowOffset(1, -1)
    self.enemyBtn.text:SetShadowColor(0, 0, 0, 0.8)
    self.enemyBtn.text:SetText(L("Team") or "Team")

    self.enemyBtn:SetScript("OnClick", function()
        self:ToggleEnemyView()
    end)
    self.enemyBtn:RegisterForClicks("LeftButtonUp")
    self.enemyBtn:SetScript("OnEnter", function(btn)
        if self.showEnemies then
            btn.text:SetTextColor(1.0, 0.55, 0.55, 1)
        else
            btn.text:SetTextColor(0.80, 0.80, 0.85, 1)
        end
        btn.bg:SetColorTexture(1, 1, 1, 0.08)
        GameTooltip:SetOwner(btn, "ANCHOR_TOP")
        GameTooltip:AddLine(L("Team / Enemy Toggle") or "Team / Enemy Toggle")
        GameTooltip:AddLine(L("Click to switch between team and enemy data") or "Click to switch between team and enemy data", 0.6, 0.6, 0.6)
        GameTooltip:AddLine(" ")
        if self.showEnemies then
            GameTooltip:AddLine(L("Currently showing: Enemy data") or "Currently showing: Enemy data", 1, 0.5, 0.5)
        else
            GameTooltip:AddLine(L("Currently showing: Team data") or "Currently showing: Team data", 0.5, 1, 0.5)
        end
        GameTooltip:Show()
    end)
    self.enemyBtn:SetScript("OnLeave", function(btn)
        if self.showEnemies then
            btn.text:SetTextColor(1.0, 0.45, 0.45, 1)
        else
            btn.text:SetTextColor(0.55, 0.55, 0.60, 1)
        end
        btn.bg:SetColorTexture(0, 0, 0, 0)
        GameTooltip:Hide()
    end)

    -- Vertical divider
    local divider = self.toolbar:CreateTexture(nil, "ARTWORK")
    divider:SetSize(1, 10)
    divider:SetPoint("LEFT", self.enemyBtn, "RIGHT", 7, 0)
    divider:SetColorTexture(0.25, 0.25, 0.30, 0.5)

    -- Segment selector
    self.segmentBtn = CreateFrame("Button", nil, self.toolbar)
    self.segmentBtn:SetHeight(16)
    self.segmentBtn:SetPoint("LEFT", divider, "RIGHT", 8, 0)
    self.segmentBtn:SetPoint("RIGHT", self.toolbar, "RIGHT", -6, 0)

    self.segmentBtn.bg = self.segmentBtn:CreateTexture(nil, "BACKGROUND")
    self.segmentBtn.bg:SetPoint("TOPLEFT", -2, 1)
    self.segmentBtn.bg:SetPoint("BOTTOMRIGHT", 2, -1)
    self.segmentBtn.bg:SetColorTexture(0, 0, 0, 0)

    self.segmentBtn.text = self.segmentBtn:CreateFontString(nil, "OVERLAY")
    SafeSetFont(self.segmentBtn.text, LocaleFallbackFont(), 9, "OUTLINE")
    self.segmentBtn.text:SetPoint("LEFT", 4, 0)
    self.segmentBtn.text:SetPoint("RIGHT", 0, 0)
    self.segmentBtn.text:SetJustifyH("LEFT")
    self.segmentBtn.text:SetWordWrap(false)
    self.segmentBtn.text:SetTextColor(0.55, 0.55, 0.60, 1)
    self.segmentBtn.text:SetShadowOffset(1, -1)
    self.segmentBtn.text:SetShadowColor(0, 0, 0, 0.8)
    self.segmentBtn.text:SetText(L("Current") or "Current")

    self.segmentBtn:SetScript("OnClick", function()
        self:CycleSegment()
    end)
    self.segmentBtn:SetScript("OnEnter", function(btn)
        btn.text:SetTextColor(0.80, 0.80, 0.85, 1)
        btn.bg:SetColorTexture(1, 1, 1, 0.08)
        GameTooltip:SetOwner(btn, "ANCHOR_TOP")
        GameTooltip:AddLine(L("Segment") or "Segment")
        GameTooltip:AddLine(L("Click to cycle segments") or "Click to cycle segments", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    self.segmentBtn:SetScript("OnLeave", function(btn)
        btn.text:SetTextColor(0.55, 0.55, 0.60, 1)
        btn.bg:SetColorTexture(0, 0, 0, 0)
        GameTooltip:Hide()
    end)
end

function Instance:CreateContentArea()
    -- Column legend. A bar reads "Name 264   1.9M 4.5K DPS 100.0%" and a bare
    -- 264 next to a name means nothing on its own. This names the parts.
    -- Deliberately a legend, not a column grid: the right-hand values are one
    -- concatenated string, so pretending to align real columns would only be
    -- accurate until someone changes a font.
    self.columnHeader = CreateFrame("Frame", nil, self.frame)
    self.columnHeader:SetHeight(13)
    self.columnHeader:SetPoint("TOPLEFT", self.toolbar, "BOTTOMLEFT", 1, -1)
    self.columnHeader:SetPoint("TOPRIGHT", self.toolbar, "BOTTOMRIGHT", -1, -1)

    self.columnHeader.left = self.columnHeader:CreateFontString(nil, "OVERLAY")
    SafeSetFont(self.columnHeader.left, LocaleFallbackFont(), 9, "")
    self.columnHeader.left:SetPoint("LEFT", 6, 0)
    self.columnHeader.left:SetJustifyH("LEFT")
    self.columnHeader.left:SetTextColor(0.50, 0.55, 0.64, 1)

    self.columnHeader.right = self.columnHeader:CreateFontString(nil, "OVERLAY")
    SafeSetFont(self.columnHeader.right, LocaleFallbackFont(), 9, "")
    self.columnHeader.right:SetPoint("RIGHT", -6, 0)
    self.columnHeader.right:SetJustifyH("RIGHT")
    self.columnHeader.right:SetTextColor(0.50, 0.55, 0.64, 1)

    -- Content frame (holds the bars)
    self.content = CreateFrame("Frame", nil, self.frame)
    self.content:SetPoint("TOPLEFT", self.columnHeader, "BOTTOMLEFT", 0, -1)
    self.content:SetPoint("BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", -1, 16)
    self.content:SetClipsChildren(true)

    -- Scroll child (bars go here)
    self.scrollChild = CreateFrame("Frame", nil, self.content)
    self.scrollChild:SetPoint("TOPLEFT", 0, 0)
    self.scrollChild:SetWidth(self.content:GetWidth() or 280)
    self.scrollChild:SetHeight(1)

    -- Mouse wheel scrolling
    self.content:EnableMouseWheel(true)
    self.content:SetScript("OnMouseWheel", function(_, delta)
        self:OnScroll(delta)
    end)

    -- IMPORTANT: Do NOT EnableMouse(true) on content - it intercepts
    -- OnEnter/OnLeave events meant for child bar frames, breaking tooltips.
    -- EnableMouseWheel works independently without EnableMouse.
    -- Right-click menu is handled by individual bars (OnClick "RightButton").

    -- Ensure scrollChild doesn't intercept mouse events from bars
    self.scrollChild:EnableMouse(false)
end

function Instance:CreateStatusBar()
    self.statusBar = CreateFrame("Frame", nil, self.frame)
    self.statusBar:SetHeight(16)
    self.statusBar:SetPoint("BOTTOMLEFT", 0, 0)
    self.statusBar:SetPoint("BOTTOMRIGHT", 0, 0)

    -- Richer gradient background
    self.statusBar.bg = self.statusBar:CreateTexture(nil, "BACKGROUND")
    self.statusBar.bg:SetAllPoints()
    self.statusBar.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(self.statusBar.bg, "HORIZONTAL", 0.06, 0.06, 0.08, 0.95, 0.04, 0.04, 0.06, 0.95)

    -- Top separator with gradient
    self.statusBar.border = self.statusBar:CreateTexture(nil, "ARTWORK")
    self.statusBar.border:SetHeight(1)
    self.statusBar.border:SetPoint("TOPLEFT", 0, 0)
    self.statusBar.border:SetPoint("TOPRIGHT", 0, 0)
    self.statusBar.border:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(self.statusBar.border, "HORIZONTAL", 0.22, 0.22, 0.28, 0.5, 0.10, 0.10, 0.14, 0.2)

    -- Bottom accent line (mirrors top accent on title bar)
    self.statusBar.bottomAccent = self.statusBar:CreateTexture(nil, "OVERLAY")
    self.statusBar.bottomAccent:SetHeight(1)
    self.statusBar.bottomAccent:SetPoint("BOTTOMLEFT", 0, 0)
    self.statusBar.bottomAccent:SetPoint("BOTTOMRIGHT", 0, 0)
    self.statusBar.bottomAccent:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(self.statusBar.bottomAccent, "HORIZONTAL", 0.50, 0.30, 1.0, 0.2, 0.20, 0.50, 1.0, 0.4)

    -- Player info (class-colored name)
    -- All three status fields share one size; the old 8pt name read as a
    -- different tier of information than the time and total next to it.
    self.statusBar.playerInfo = self.statusBar:CreateFontString(nil, "OVERLAY")
    SafeSetFont(self.statusBar.playerInfo, LocaleFallbackFont(), 9, "OUTLINE")
    self.statusBar.playerInfo:SetPoint("LEFT", 6, 0)
    self.statusBar.playerInfo:SetShadowOffset(1, -1)
    self.statusBar.playerInfo:SetShadowColor(0, 0, 0, 0.9)

    local playerName = UnitName("player")
    local _, playerClass = UnitClass("player")
    local r, g, b = Utils.GetClassColor(playerClass)
    self.statusBar.playerInfo:SetText(string.format("|cff%02x%02x%02x", r*255, g*255, b*255) .. (playerName or "Unknown") .. "|r")

    -- Combat time — clock-icon prefix + brighter text
    self.statusBar.time = self.statusBar:CreateFontString(nil, "OVERLAY")
    SafeSetFont(self.statusBar.time, LocaleFallbackFont(), 9, "OUTLINE")
    self.statusBar.time:SetPoint("CENTER", 0, 0)
    self.statusBar.time:SetTextColor(0.85, 0.78, 0.55, 1)  -- warm gold
    self.statusBar.time:SetShadowOffset(1, -1)
    self.statusBar.time:SetShadowColor(0, 0, 0, 0.9)
    self.statusBar.time:SetText(UI.CLOCK_ICON .. "  0:00")

    -- Total value — bright accent
    self.statusBar.total = self.statusBar:CreateFontString(nil, "OVERLAY")
    SafeSetFont(self.statusBar.total, LocaleFallbackFont(), 9, "OUTLINE")
    self.statusBar.total:SetPoint("RIGHT", -8, 0)
    self.statusBar.total:SetTextColor(1, 1, 1, 1)
    self.statusBar.total:SetShadowOffset(1, -1)
    self.statusBar.total:SetShadowColor(0, 0, 0, 0.95)
    self.statusBar.total:SetText("|cff8890a0" .. (L("Total:") or "Total:") .. "|r 0")

    -- The time used to be flanked by two 1px stripes. At this size they don't
    -- read as framing — they read as stray pipe characters sitting next to the
    -- clock. Whitespace separates the three status fields well enough on its
    -- own, so the stripes are gone.
end

function Instance:CreateResizeHandle()
    self.resizeHandle = CreateFrame("Frame", nil, self.frame)
    self.resizeHandle:SetSize(14, 14)
    self.resizeHandle:SetPoint("BOTTOMRIGHT", -1, 1)
    self.resizeHandle:EnableMouse(true)
    self.resizeHandle:SetFrameLevel(self.frame:GetFrameLevel() + 10)

    -- Custom minimalist grip dots (3 diagonal dots)
    local dotSize = 2
    local dotColor = {0.35, 0.40, 0.50, 0.5}
    for i = 0, 2 do
        local dot = self.resizeHandle:CreateTexture(nil, "OVERLAY")
        dot:SetSize(dotSize, dotSize)
        dot:SetPoint("BOTTOMRIGHT", -(i * 4) - 2, (i * 4) + 2)
        dot:SetColorTexture(dotColor[1], dotColor[2], dotColor[3], dotColor[4])
        if i == 0 then
            -- Extra dot for bottom-right cluster
            local dot2 = self.resizeHandle:CreateTexture(nil, "OVERLAY")
            dot2:SetSize(dotSize, dotSize)
            dot2:SetPoint("BOTTOMRIGHT", -2, 6)
            dot2:SetColorTexture(dotColor[1], dotColor[2], dotColor[3], dotColor[4])
            local dot3 = self.resizeHandle:CreateTexture(nil, "OVERLAY")
            dot3:SetSize(dotSize, dotSize)
            dot3:SetPoint("BOTTOMRIGHT", -6, 2)
            dot3:SetColorTexture(dotColor[1], dotColor[2], dotColor[3], dotColor[4])
        end
    end

    self.frame:SetResizeBounds(180, 80, 600, 800)

    self.resizeHandle:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" and not (EDM.db and EDM.db.profile.locked) then
            self.frame:StartSizing("BOTTOMRIGHT")
        end
    end)

    self.resizeHandle:SetScript("OnMouseUp", function()
        self.frame:StopMovingOrSizing()
        self:SavePosition()
        self:UpdateLayout()
    end)
end

function Instance:SetupScripts()
    -- Frame dragging from anywhere when unlocked
    self.frame:RegisterForDrag("LeftButton")
    self.frame:SetScript("OnDragStart", function()
        if not (EDM.db and EDM.db.profile.locked) then
            self.frame:StartMoving()
        end
    end)
    self.frame:SetScript("OnDragStop", function()
        self.frame:StopMovingOrSizing()
        self:SavePosition()
    end)

    -- Right-click to open settings (works even when title bar is hidden)
    self.frame:SetScript("OnMouseDown", function(_, button)
        if button == "RightButton" then
            if EDM.Config then
                EDM.Config:ShowQuickPanel()
            end
        end
    end)

    -- Size changed
    self.frame:SetScript("OnSizeChanged", function()
        self:UpdateLayout()
    end)
end

-- Accent color for the current mode category: damage = red/orange,
-- healing = green, everything else (utility) = violet/blue. Drives the
-- title-bar accent line so the header communicates the active view at a
-- glance. Returns r, g, b (0–1).
function Instance:ModeAccentColor()
    local m = self.mode
    local DM = C.DISPLAY_MODE
    if m == DM.HEALING_DONE or m == DM.HPS or m == DM.HEALING_TAKEN
       or m == DM.ABSORBS or m == DM.OVERHEALING then
        return 0.30, 0.85, 0.45            -- green
    elseif m == DM.DAMAGE_DONE or m == DM.DPS or m == DM.DAMAGE_TAKEN
       or m == DM.ENEMY_DAMAGE_TAKEN or m == DM.AVOIDABLE_DAMAGE_TAKEN then
        return 1.00, 0.45, 0.20            -- orange/red
    end
    return 0.55, 0.45, 1.00                -- violet (utility)
end

-- Tint the title-bar accent line + glow to match the current mode.
function Instance:UpdateTitleAccent()
    if not self.titleBar or not self.titleBar.topAccent then return end
    local r, g, b = self:ModeAccentColor()
    -- Bright leading edge fading to a cooler, dimmer trailing edge.
    EDM_SG(self.titleBar.topAccent, "HORIZONTAL", r, g, b, 0.75, r * 0.55, g * 0.55, b * 0.75, 0.30)
    if self.titleBar.accentGlow then
        EDM_SG(self.titleBar.accentGlow, "VERTICAL", 0.12, 0.12, 0.16, 0, r, g, b, 0.10)
    end
end

function Instance:UpdateTitle()
    -- v2.4.14: the toolbar's mode button already shows the current mode
    -- ("Verursachter Schaden" etc.) right below the title. Title used to
    -- repeat it which looked cluttered and pushed the brand off-screen on
    -- narrow windows. Title now shows only the brand + optional enemy
    -- indicator; mode lives exclusively in the toolbar button.
    local suffix = ""
    if self.showEnemies then
        suffix = "  |cffff6666[Enemy]|r"
    end
    -- The brand wordmark (C.Wordmark), the same everywhere.
    self.titleText:SetText(C.Wordmark(true) .. suffix)

    -- Keep the accent line in sync with the active mode category.
    self:UpdateTitleAccent()
end

function Instance:ShowModeMenu()
    -- Create custom menu frame instead of UIDropDownMenu (more reliable click handling)
    if not self.customMenu then
        self.customMenu = self:CreateCustomMenu()
    end

    -- Position at cursor
    local x, y = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    self.customMenu:ClearAllPoints()
    self.customMenu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale, y / scale)
    self.customMenu:Show()
    self.customMenu:Raise()
end

function Instance:CreateCustomMenu()
    -- Three-column picker: Damage | Healing | Other.
    -- Each item is an icon pill (icon + label) with a violet→blue hover
    -- gradient and a checkmark dot on the currently-active mode.

    -- Combat-log clients get a 4th "Resources" column (CLEU-only data that
    -- C_DamageMeter can't provide). Keyed on the data source, not the client:
    -- Forever is not Retail but has no combat log either.
    local numCols   = EDM.useMeterAPI and 3 or 4
    local COL_W     = 168
    local COL_PAD   = 12
    local ROW_H     = 22
    local MENU_W    = COL_PAD + (COL_W * numCols) + (COL_PAD * (numCols - 1)) + COL_PAD
    local HEADER_H  = 22

    local menu = CreateFrame("Frame", "EDMCustomMenu" .. self.id, UIParent, "BackdropTemplate")
    menu:SetSize(MENU_W, 220)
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
    menu:SetBackdropColor(0.055, 0.055, 0.08, 0.98)
    menu:SetBackdropBorderColor(0.25, 0.28, 0.38, 0.9)

    -- Top accent halo
    local halo = menu:CreateTexture(nil, "OVERLAY")
    halo:SetHeight(2)
    halo:SetPoint("TOPLEFT", 1, -1)
    halo:SetPoint("TOPRIGHT", -1, -1)
    halo:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(halo, "HORIZONTAL", 0.60, 0.50, 1.0, 0.9, 0.48, 0.72, 1.0, 0.9)

    local self_ref = self

    -- Column header
    local function CreateColHeader(colX, text, color, iconFile)
        local frame = CreateFrame("Frame", nil, menu)
        frame:SetSize(COL_W, HEADER_H)
        frame:SetPoint("TOPLEFT", colX, -8)

        if iconFile then
            local icon = frame:CreateTexture(nil, "OVERLAY")
            icon:SetSize(14, 14); icon:SetPoint("LEFT", 4, 0)
            icon:SetTexture(iconFile)
            -- White line icon, tinted with the header's own colour ("|cffRRGGBB").
            local r = tonumber(color:sub(5, 6), 16) or 255
            local g = tonumber(color:sub(7, 8), 16) or 255
            local b = tonumber(color:sub(9, 10), 16) or 255
            icon:SetVertexColor(r / 255, g / 255, b / 255, 1)
        end

        local fs = frame:CreateFontString(nil, "OVERLAY")
        SafeSetFont(fs, LocaleFallbackFont(), 12, "OUTLINE")
        fs:SetPoint("LEFT", iconFile and 22 or 4, 0)
        fs:SetText(color .. text .. "|r")

        -- Hairline under header
        local line = frame:CreateTexture(nil, "BORDER")
        line:SetPoint("BOTTOMLEFT", 2, 2)
        line:SetPoint("BOTTOMRIGHT", -2, 2)
        line:SetHeight(1)
        line:SetColorTexture(1, 1, 1, 1)
        EDM_SG(line, "HORIZONTAL", 0.60, 0.50, 1.0, 0.55, 0.48, 0.72, 1.0, 0.55)
        -- kept so Nova can recolour it (Nova:KitMenu)
        menu._hdrLines = menu._hdrLines or {}
        menu._hdrLines[#menu._hdrLines + 1] = line
        return frame
    end

    -- Item row with icon + label
    local function CreateItem(colX, row, text, mode, iconFile)
        local yOff = -(8 + HEADER_H + (row - 1) * ROW_H)
        local btn = CreateFrame("Button", nil, menu, "BackdropTemplate")
        btn:SetSize(COL_W, ROW_H - 2)
        btn:SetPoint("TOPLEFT", colX, yOff)

        -- Background fill (hover gradient on enter)
        local bg = btn:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(1, 1, 1, 1)
        bg:SetVertexColor(0, 0, 0, 0)
        btn.bg = bg

        -- Active marker (left stripe)
        local stripe = btn:CreateTexture(nil, "ARTWORK")
        stripe:SetPoint("TOPLEFT", 0, 0)
        stripe:SetPoint("BOTTOMLEFT", 0, 0)
        stripe:SetWidth(2)
        stripe:SetColorTexture(1, 1, 1, 1)
        EDM_SG(stripe, "VERTICAL", 0.60, 0.50, 1.0, 1, 0.48, 0.72, 1.0, 1)
        stripe:Hide()
        btn.stripe = stripe

        -- Icon
        local icon = btn:CreateTexture(nil, "ARTWORK")
        icon:SetSize(15, 15); icon:SetPoint("LEFT", 6, 0)
        icon:SetTexture(iconFile or 136243)
        -- White line icon in the mode's category colour (damage orange,
        -- healing green, the rest violet) -- the same colour the toolbar
        -- chip takes once the mode is picked.
        local ir, ig, ib = self_ref.ModeAccentColor({ mode = mode })
        icon:SetVertexColor(ir * 0.7 + 0.3, ig * 0.7 + 0.3, ib * 0.7 + 0.3, 1)
        btn.icon = icon

        -- Label
        local label = btn:CreateFontString(nil, "OVERLAY")
        SafeSetFont(label, LocaleFallbackFont(), 11, "")
        label:SetPoint("LEFT", icon, "RIGHT", 6, 0)
        label:SetText(text)
        label:SetTextColor(0.88, 0.90, 0.95, 1)
        btn.label = label

        local function refreshActive()
            if self_ref.mode == mode then
                bg:SetVertexColor(0.48, 0.72, 1.0, 0.18)
                stripe:Show()
                label:SetTextColor(1, 1, 1, 1)
            else
                bg:SetVertexColor(0, 0, 0, 0)
                stripe:Hide()
                label:SetTextColor(0.88, 0.90, 0.95, 1)
            end
        end

        btn:SetScript("OnEnter", function()
            bg:SetVertexColor(0.60, 0.50, 1.0, 0.28)
            label:SetTextColor(1, 1, 1, 1)
        end)
        btn:SetScript("OnLeave", function() refreshActive() end)
        btn:SetScript("OnClick", function()
            self_ref:SetMode(mode)
            menu:Hide()
        end)
        btn.mode = mode
        btn._refresh = refreshActive
        refreshActive()
        return btn
    end

    local colX = {
        COL_PAD,
        COL_PAD + COL_W + COL_PAD,
        COL_PAD + (COL_W + COL_PAD) * 2,
        COL_PAD + (COL_W + COL_PAD) * 3,
    }

    -- Icon palette (Blizzard Interface\Icons paths)
    -- NOTE: All paths must exist on Classic/TBC. MoP+ or WotLK-only icons
    -- (ability_hunter_focusfire, achievement_boss_lichking) fail silently
    -- on Classic/TBC Anniversary and show a blank space.
    -- The addon's own line icons (Textures/mode_*), white so they can be
    -- tinted per category -- see CreateItem / CreateColHeader. They replace
    -- the spell icons used before, several of which do not exist on every
    -- client and drew blank squares there.
    local MODE_ICON = "Interface\\AddOns\\EpicDamageMeter\\Textures\\mode_"
    local ICO = {
        damageDone       = MODE_ICON .. "damage",
        dps              = MODE_ICON .. "dps",
        damageTaken      = MODE_ICON .. "damagetaken",
        enemyDamageTaken = MODE_ICON .. "enemydamage",
        avoidable        = MODE_ICON .. "avoidable",
        healingDone      = MODE_ICON .. "healing",
        hps              = MODE_ICON .. "hps",
        overhealing      = MODE_ICON .. "overhealing",
        healingTaken     = MODE_ICON .. "healingtaken",
        absorbs          = MODE_ICON .. "absorbs",
        potions          = MODE_ICON .. "potions",
        interrupts       = MODE_ICON .. "interrupts",
        dispels          = MODE_ICON .. "dispels",
        deaths           = MODE_ICON .. "deaths",
        threat           = MODE_ICON .. "threat",
        healFriendship   = MODE_ICON .. "friendlyfire",
        casts            = MODE_ICON .. "casts",
        ccBreaks         = MODE_ICON .. "ccbreaks",
        resurrects       = MODE_ICON .. "resurrects",
        friendlyFire     = MODE_ICON .. "friendlyfire",
        resources        = MODE_ICON .. "otherresources",
        manaGained       = MODE_ICON .. "mana",
        rageGained       = MODE_ICON .. "rage",
        energyGained     = MODE_ICON .. "energy",
        runicGained      = MODE_ICON .. "runic",
        focusGained      = MODE_ICON .. "energy",
        killingBlows     = MODE_ICON .. "killingblows",
        absorbedHealing  = MODE_ICON .. "absorbedhealing",
        buffUptime       = MODE_ICON .. "buffuptime",
        debuffUptime     = MODE_ICON .. "debuffuptime",
        voidzone         = MODE_ICON .. "voidzones",
        spellDmgTaken    = MODE_ICON .. "spelldamage",
        enemyHealing     = MODE_ICON .. "enemyhealing",
        otherResources   = MODE_ICON .. "otherresources",
        alternatePower   = MODE_ICON .. "otherresources",
        defensiveCds     = MODE_ICON .. "defensives",
    }

    menu._items = {}

    -- ── Column 1: Schaden (Damage) ──
    CreateColHeader(colX[1], L("Damage") or "Damage", "|cffff7a7a", ICO.damageDone)
    menu._items[#menu._items+1] = CreateItem(colX[1], 1, L("Damage Done")         or "Damage Done",          C.DISPLAY_MODE.DAMAGE_DONE,         ICO.damageDone)
    menu._items[#menu._items+1] = CreateItem(colX[1], 2, L("DPS")                 or "DPS",                  C.DISPLAY_MODE.DPS,                 ICO.dps)
    menu._items[#menu._items+1] = CreateItem(colX[1], 3, L("Damage Taken")        or "Damage Taken",         C.DISPLAY_MODE.DAMAGE_TAKEN,        ICO.damageTaken)
    menu._items[#menu._items+1] = CreateItem(colX[1], 4, L("Enemy Damage Taken")  or "Enemy Damage Taken",   C.DISPLAY_MODE.ENEMY_DAMAGE_TAKEN,  ICO.enemyDamageTaken)
    menu._items[#menu._items+1] = CreateItem(colX[1], 5, L("Avoidable Damage")    or "Avoidable Damage",     C.DISPLAY_MODE.AVOIDABLE_DAMAGE_TAKEN, ICO.avoidable)

    -- ── Column 2: Heilung (Healing) ──
    CreateColHeader(colX[2], L("Healing") or "Healing", "|cff8cff8c", ICO.healingDone)
    menu._items[#menu._items+1] = CreateItem(colX[2], 1, L("Healing Done")    or "Healing Done",    C.DISPLAY_MODE.HEALING_DONE, ICO.healingDone)
    menu._items[#menu._items+1] = CreateItem(colX[2], 2, L("HPS")             or "HPS",             C.DISPLAY_MODE.HPS,          ICO.hps)
    menu._items[#menu._items+1] = CreateItem(colX[2], 3, L("Overhealing")     or "Overhealing",     C.DISPLAY_MODE.OVERHEALING,  ICO.overhealing)
    menu._items[#menu._items+1] = CreateItem(colX[2], 4, L("Absorbs")         or "Absorbs",         C.DISPLAY_MODE.ABSORBS,      ICO.absorbs)
    menu._items[#menu._items+1] = CreateItem(colX[2], 5, L("Potions")         or "Potions",         C.DISPLAY_MODE.POTIONS,      ICO.potions)

    -- ── Column 3: Sonstiges (Other) ──
    CreateColHeader(colX[3], L("Other") or "Other", "|cffaab4ff", ICO.interrupts)
    menu._items[#menu._items+1] = CreateItem(colX[3], 1, L("Interrupts") or "Interrupts", C.DISPLAY_MODE.INTERRUPTS, ICO.interrupts)
    menu._items[#menu._items+1] = CreateItem(colX[3], 2, L("Dispels")    or "Dispels",    C.DISPLAY_MODE.DISPELS,    ICO.dispels)
    menu._items[#menu._items+1] = CreateItem(colX[3], 3, L("Deaths")     or "Deaths",     C.DISPLAY_MODE.DEATHS,     ICO.deaths)

    local maxRows = 5 -- tallest column

    -- Threat & Casts aren't part of the reference meter's Classic attribute
    -- set, so on the combat-log clients they stay out. Where the meter API is
    -- the source they stay in, matching C.DISPLAY_MODE_ORDER, which is keyed
    -- on the same flag.
    if EDM.useMeterAPI then
        menu._items[#menu._items+1] = CreateItem(colX[3], 4, L("Threat")     or "Threat",     C.DISPLAY_MODE.THREAT,     ICO.threat)
        menu._items[#menu._items+1] = CreateItem(colX[3], 5, L("Casts")      or "Casts",      C.DISPLAY_MODE.CASTS,      ICO.casts)
    end

    -- Combat-log-only modes (C_DamageMeter doesn't supply these). Gated on
    -- the same flag as the Threat/Casts block above: on Forever both used to
    -- pass, and CC Breaks / Resurrects were drawn on top of Threat / Casts.
    if not EDM.useMeterAPI then
        menu._items[#menu._items+1] = CreateItem(colX[1], 6, L("Friendly Fire")    or "Friendly Fire",    C.DISPLAY_MODE.FRIENDLY_FIRE, ICO.friendlyFire)
        menu._items[#menu._items+1] = CreateItem(colX[1], 7, L("Killing Blows")    or "Killing Blows",    C.DISPLAY_MODE.KILLING_BLOWS, ICO.killingBlows)
        menu._items[#menu._items+1] = CreateItem(colX[1], 8, L("Auras & Void Zones") or "Auras & Void Zones", C.DISPLAY_MODE.VOIDZONE_DAMAGE, ICO.voidzone)
        menu._items[#menu._items+1] = CreateItem(colX[1], 9, L("Damage Taken by Spell") or "Damage Taken by Spell", C.DISPLAY_MODE.DAMAGE_TAKEN_BY_SPELL, ICO.spellDmgTaken)
        menu._items[#menu._items+1] = CreateItem(colX[2], 6, L("Healing Received") or "Healing Received", C.DISPLAY_MODE.HEALING_TAKEN, ICO.healingTaken)
        menu._items[#menu._items+1] = CreateItem(colX[2], 7, L("Absorbed Healing") or "Absorbed Healing", C.DISPLAY_MODE.ABSORBED_HEALING, ICO.absorbedHealing)
        menu._items[#menu._items+1] = CreateItem(colX[2], 8, L("Enemy Healing Done") or "Enemy Healing Done", C.DISPLAY_MODE.ENEMY_HEALING, ICO.enemyHealing)
        menu._items[#menu._items+1] = CreateItem(colX[3], 4, L("CC Breaks")        or "CC Breaks",        C.DISPLAY_MODE.CC_BREAKS,     ICO.ccBreaks)
        menu._items[#menu._items+1] = CreateItem(colX[3], 5, L("Resurrects")       or "Resurrects",       C.DISPLAY_MODE.RESURRECTS,    ICO.resurrects)
        menu._items[#menu._items+1] = CreateItem(colX[3], 6, L("Defensive Cooldowns") or "Defensive Cooldowns", C.DISPLAY_MODE.DEFENSIVE_COOLDOWNS, ICO.defensiveCds)
        menu._items[#menu._items+1] = CreateItem(colX[3], 7, L("Buff Uptime")      or "Buff Uptime",      C.DISPLAY_MODE.BUFF_UPTIME,   ICO.buffUptime)
        menu._items[#menu._items+1] = CreateItem(colX[3], 8, L("Debuff Uptime")    or "Debuff Uptime",    C.DISPLAY_MODE.DEBUFF_UPTIME, ICO.debuffUptime)

        -- ── Column 4: Ressourcen (Resources) — the reference meter's exact
        -- energy sub-attributes: mana, rage, energy, runic power, other
        -- resources, alternate power. No invented totals.
        CreateColHeader(colX[4], L("Resources") or "Resources", "|cffffe066", ICO.resources)
        menu._items[#menu._items+1] = CreateItem(colX[4], 1, L("Mana Gained")           or "Mana Gained",           C.DISPLAY_MODE.MANA_GAINED,         ICO.manaGained)
        menu._items[#menu._items+1] = CreateItem(colX[4], 2, L("Rage Generated")        or "Rage Generated",        C.DISPLAY_MODE.RAGE_GAINED,         ICO.rageGained)
        menu._items[#menu._items+1] = CreateItem(colX[4], 3, L("Energy Generated")      or "Energy Generated",      C.DISPLAY_MODE.ENERGY_GAINED,       ICO.energyGained)
        menu._items[#menu._items+1] = CreateItem(colX[4], 4, L("Runic Power Generated") or "Runic Power Generated", C.DISPLAY_MODE.RUNIC_POWER_GAINED,  ICO.runicGained)
        menu._items[#menu._items+1] = CreateItem(colX[4], 5, L("Other Resources")       or "Other Resources",       C.DISPLAY_MODE.OTHER_RESOURCES,     ICO.otherResources)
        menu._items[#menu._items+1] = CreateItem(colX[4], 6, L("Alternate Power")       or "Alternate Power",       C.DISPLAY_MODE.ALTERNATE_POWER,     ICO.alternatePower)
        maxRows = 9
    end

    menu:SetHeight(8 + HEADER_H + maxRows * ROW_H + 8)

    -- ESCAPE-to-close via UISpecialFrames (no protected SetPropagateKeyboardInput)
    local menuName = "EDMCustomMenu" .. self_ref.id
    menu:SetScript("OnShow", function()
        -- Add to UISpecialFrames so pressing ESCAPE hides the menu
        local found = false
        for i, name in ipairs(UISpecialFrames) do
            if name == menuName then found = true; break end
        end
        if not found then
            tinsert(UISpecialFrames, menuName)
        end
        -- Update check marks
        for _, child in pairs({menu:GetChildren()}) do
            if child.mode and child.check then
                child.check:SetShown(self_ref.mode == child.mode)
            end
        end
    end)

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

function Instance:SetMode(mode)
    self.mode = mode
    self:UpdateTitle()
    self.modeBtn.text:SetText(L(C.DISPLAY_MODE_NAMES[self.mode] or "Damage") or C.DISPLAY_MODE_NAMES[self.mode] or "Damage")
    if self.ResizeModeBtn then self:ResizeModeBtn() end
    -- Invalidate dirty-check so all bars re-render with new mode's values
    self:InvalidateBarCache()
    -- Threat needs an immediate poll so bars show data before the next
    -- UNIT_THREAT_LIST_UPDATE (may be seconds away if combat is calm).
    if mode == C.DISPLAY_MODE.THREAT and EDM.Modules and EDM.Modules.Threat then
        EDM.Modules.Threat:Update()
    end
    self:UpdateBars()
    -- Save mode change immediately so it persists after reload
    self:SavePosition()
end

function Instance:CycleMode(direction)
    direction = direction or 1
    local modes = {
        C.DISPLAY_MODE.DAMAGE_DONE,
        C.DISPLAY_MODE.DPS,
        C.DISPLAY_MODE.HEALING_DONE,
        C.DISPLAY_MODE.HPS,
        C.DISPLAY_MODE.DAMAGE_TAKEN,
        C.DISPLAY_MODE.DEATHS,
        C.DISPLAY_MODE.INTERRUPTS,
        C.DISPLAY_MODE.DISPELS,
        C.DISPLAY_MODE.ABSORBS,
        C.DISPLAY_MODE.OVERHEALING,
        C.DISPLAY_MODE.ENEMY_DAMAGE_TAKEN,
    }

    local currentIndex = 1
    for i, m in ipairs(modes) do
        if m == self.mode then
            currentIndex = i
            break
        end
    end

    currentIndex = currentIndex + direction
    if currentIndex > #modes then currentIndex = 1 end
    if currentIndex < 1 then currentIndex = #modes end

    self:SetMode(modes[currentIndex])
end

-- Toggle between Team and Enemy data view (PvP feature)
-- When showEnemies=true, DamageDone/DPS map to EnemyDamageTaken via C_DamageMeter
function Instance:ToggleEnemyView()
    self.showEnemies = not self.showEnemies

    -- Update toggle button appearance
    if self.enemyBtn and self.enemyBtn.text then
        if self.showEnemies then
            self.enemyBtn.text:SetText("|cffff6666" .. (L("Enemy") or "Enemy") .. "|r")
            self.enemyBtn.text:SetTextColor(1.0, 0.45, 0.45, 1)
        else
            self.enemyBtn.text:SetText(L("Team") or "Team")
            self.enemyBtn.text:SetTextColor(0.55, 0.55, 0.60, 1)
        end
    end

    -- Update title to reflect enemy view
    self:UpdateTitle()

    -- Invalidate bar cache and force re-render
    self:InvalidateBarCache()
    self:UpdateBars()
end

function Instance:SetSegment(segmentIndex)
    local DB = EDM.Database
    if segmentIndex == 0 then
        -- Current fight
        self.segment = C.SEGMENT_TYPE.CURRENT
        self.segmentIndex = 0
        self.blzSessionId = nil
        self.segmentBtn.text:SetText(L("Current") or "Current")
    elseif segmentIndex == -1 then
        -- Overall
        self.segment = C.SEGMENT_TYPE.OVERALL
        self.segmentIndex = -1
        self.blzSessionId = nil
        self.segmentBtn.text:SetText(L("Overall") or "Overall")
    else
        -- Past fight (segmentIndex = 1..N in DB.Data.segments)
        self.segment = C.SEGMENT_TYPE.CURRENT  -- use CURRENT type for DB path
        self.segmentIndex = segmentIndex
        -- Store Blizzard session ID if available (for C_DamageMeter API)
        local seg = DB and DB.Data.segments and DB.Data.segments[segmentIndex]
        self.blzSessionId = seg and seg.blzSessionId or nil
        local label
        if seg and DB.GetSegmentLabel then
            label = DB:GetSegmentLabel(seg, segmentIndex)
        else
            label = seg and (seg.enemy or seg.bossName) or ("Fight #" .. segmentIndex)
        end
        self.segmentBtn.text:SetText(label or ("Fight #" .. segmentIndex))
    end
    self:InvalidateBarCache()
    self:UpdateBars()
end

function Instance:CycleSegment()
    -- Show dropdown menu with all available segments
    self:ShowSegmentMenu()
end

function Instance:ShowSegmentMenu()
    local DB = EDM.Database
    if not DB then return end

    -- Reuse or create menu frame
    if not self.segmentMenu then
        self.segmentMenu = CreateFrame("Frame", "EDMSegmentMenu" .. self.id, UIParent, "BackdropTemplate")
        self.segmentMenu:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        self.segmentMenu:SetBackdropColor(0.08, 0.08, 0.10, 0.95)
        self.segmentMenu:SetBackdropBorderColor(0.25, 0.30, 0.45, 0.8)
        self.segmentMenu:SetFrameStrata("FULLSCREEN_DIALOG")
        self.segmentMenu:SetClampedToScreen(true)
        self.segmentMenu:EnableMouse(true)
        self.segmentMenu.buttons = {}
        -- Close on escape or clicking elsewhere
        self.segmentMenu:SetScript("OnShow", function(f)
            f:SetScript("OnUpdate", function(self2)
                -- The frame method, not the global MouseIsOver() helper: that
                -- global no longer exists on the client and this handler runs
                -- every frame, so it threw on each one for as long as the menu
                -- was open. The three other "click outside to close" menus in
                -- this addon always used the method and never broke.
                if not self2:IsMouseOver() and IsMouseButtonDown("LeftButton") then
                    self2:Hide()
                end
            end)
        end)
    end

    local menu = self.segmentMenu

    -- Clear old buttons
    for _, btn in ipairs(menu.buttons) do btn:Hide() end

    local segments = DB.Data.segments or {}
    local itemCount = 2 + #segments  -- Current + Overall + past fights
    local itemHeight = 22
    local menuWidth = 200
    local yOff = -4

    -- Helper to create/reuse a menu button
    local function GetButton(index)
        if not menu.buttons[index] then
            local btn = CreateFrame("Button", nil, menu)
            btn:SetHeight(itemHeight)
            btn.text = btn:CreateFontString(nil, "OVERLAY")
            SafeSetFont(btn.text, LocaleFallbackFont(), 10, "OUTLINE")
            btn.text:SetPoint("LEFT", 8, 0)
            btn.text:SetPoint("RIGHT", -8, 0)
            btn.text:SetJustifyH("LEFT")
            btn.highlight = btn:CreateTexture(nil, "HIGHLIGHT")
            btn.highlight:SetAllPoints()
            btn.highlight:SetColorTexture(0.2, 0.3, 0.5, 0.3)
            btn.selected = btn:CreateTexture(nil, "BACKGROUND")
            btn.selected:SetAllPoints()
            btn.selected:SetColorTexture(0.15, 0.20, 0.35, 0.5)
            menu.buttons[index] = btn
        end
        local btn = menu.buttons[index]
        btn:Show()
        return btn
    end

    local idx = 1

    -- Current
    local btn = GetButton(idx)
    btn:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, yOff)
    btn:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -4, yOff)
    btn.text:SetText("|cff00ff00" .. (L("Current") or "Current") .. "|r")
    btn.selected:SetShown(self.segmentIndex == 0)
    local selfRef = self
    btn:SetScript("OnClick", function() selfRef:SetSegment(0); menu:Hide() end)
    yOff = yOff - itemHeight
    idx = idx + 1

    -- Overall
    btn = GetButton(idx)
    btn:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, yOff)
    btn:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -4, yOff)
    btn.text:SetText("|cff6699ff" .. (L("Overall") or "Overall") .. "|r")
    btn.selected:SetShown(self.segmentIndex == -1)
    btn:SetScript("OnClick", function() selfRef:SetSegment(-1); menu:Hide() end)
    yOff = yOff - itemHeight
    idx = idx + 1

    -- Separator line
    if #segments > 0 then
        local sep = GetButton(idx)
        sep:SetPoint("TOPLEFT", menu, "TOPLEFT", 8, yOff - 2)
        sep:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -8, yOff - 2)
        sep:SetHeight(1)
        sep:EnableMouse(false)
        sep.text:SetText("")
        sep.selected:Hide()
        sep.highlight:Hide()
        if not sep.sepLine then
            sep.sepLine = sep:CreateTexture(nil, "OVERLAY")
            sep.sepLine:SetAllPoints()
            sep.sepLine:SetColorTexture(0.3, 0.4, 0.6, 0.4)
        end
        sep.sepLine:Show()
        yOff = yOff - 5
        idx = idx + 1

        -- Header for past fights
        local header = GetButton(idx)
        header:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, yOff)
        header:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -4, yOff)
        header:SetHeight(16)
        header:EnableMouse(false)
        header.text:SetText("|cff666688" .. (L("Fight History") or "Fight History") .. "|r")
        header.selected:Hide()
        header.highlight:Hide()
        if header.sepLine then header.sepLine:Hide() end
        yOff = yOff - 16
        idx = idx + 1
    end

    -- Past fights (skip dead segments without any combat data — they'd only
    -- show empty zeros when selected)
    for i, seg in ipairs(segments) do
        local hasData = seg == DB.Data.currentSegment
            or (tonumber(tostring(seg.totalDamage or 0)) or 0) > 0
            or (tonumber(tostring(seg.totalHealing or 0)) or 0) > 0
        if not hasData and seg.actors then
            for _, a in pairs(seg.actors) do
                -- tonumber(tostring()) washes SecretValue taint (PvP arenas)
                if (tonumber(tostring(a.damage or 0)) or 0) > 0
                   or (tonumber(tostring(a.healing or 0)) or 0) > 0 then hasData = true break end
            end
        end
        if hasData then
        btn = GetButton(idx)
        btn:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, yOff)
        btn:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -4, yOff)
        btn:SetHeight(itemHeight)
        btn:EnableMouse(true)
        if btn.sepLine then btn.sepLine:Hide() end
        btn.highlight:Show()

        -- Use the label helper from Database if available
        local label
        if DB.GetSegmentLabel then
            label = DB:GetSegmentLabel(seg, i)
        else
            label = seg.enemy or seg.bossName or seg.name or "Unknown"
        end

        local duration = DB:GetSegmentDuration(seg)
        local timeStr = Utils.FormatTime(duration)
        local dmg = Utils.FormatNumber(seg.totalDamage or 0)

        -- Color: current fight = yellow, boss fights = orange, regular = gray
        local color
        if i == 1 then
            color = "|cffffffaa"
        elseif seg.bossName or seg.type == C.SEGMENT_TYPE.BOSS then
            color = "|cffff9933"
        else
            color = "|cffaaaaaa"
        end

        btn.text:SetText(color .. label .. "|r  |cff555555" .. timeStr .. "  " .. dmg .. "|r")
        btn.selected:SetShown(self.segmentIndex == i)
        btn.selected:Show()
        local segIdx = i
        btn:SetScript("OnClick", function() selfRef:SetSegment(segIdx); menu:Hide() end)
        yOff = yOff - itemHeight
        idx = idx + 1
        end
    end

    local totalHeight = (idx - 1) * itemHeight + 8 + (#segments > 0 and 21 or 0)
    menu:SetSize(menuWidth + 40, totalHeight)

    -- Position below the segment button
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", self.segmentBtn, "BOTTOMLEFT", 0, -2)
    menu:Show()
end

function Instance:OnScroll(delta)
    local maxScroll = math.max(0, self.barCount - self:GetVisibleBarCount())
    self.scrollOffset = self.scrollOffset - delta
    self.scrollOffset = math.max(0, math.min(maxScroll, self.scrollOffset))
    self:LayoutBars()
end

function Instance:GetVisibleBarCount()
    local contentHeight = self.content:GetHeight() or 150
    local barHeight = (EDM.db and EDM.db.profile.bars.height) or 18
    local spacing = (EDM.db and EDM.db.profile.bars.spacing) or 1
    return math.floor(contentHeight / (barHeight + spacing))
end

function Instance:UpdateLayout()
    if self.scrollChild then
        self.scrollChild:SetWidth(self.content:GetWidth() or 280)
    end
    self:LayoutBars(true) -- force layout on resize (content width changed)
end

function Instance:SavePosition()
    if not EDM.db then return end

    -- Refuse to overwrite a stored position with one the user never chose.
    -- A window still sitting where the default put it has nothing worth
    -- saving, and writing it destroys whatever was there -- which is exactly
    -- what happened every logout once a restore had failed.
    if self._placedBy == "default" and not self._userPlaced then
        local stored = EDM.db.char and EDM.db.char.windows and EDM.db.char.windows[self.id]
        local storedProf = EDM.db.profile and EDM.db.profile._windows
            and EDM.db.profile._windows[self.id]
        if (stored and stored.point) or (storedProf and storedProf.point) then
            -- The position stays, but the mode is the user's choice all the
            -- same: returning here lost every mode picked in a window that
            -- had not been dragged yet.
            if stored then stored.mode = self.mode end
            if storedProf then storedProf.mode = self.mode end
            return
        end
    end

    -- Initialize char table if needed
    EDM.db.char = EDM.db.char or {}
    EDM.db.char.windows = EDM.db.char.windows or {}

    local point, _, relPoint, x, y = self.frame:GetPoint()
    local width, height = self.frame:GetSize()

    -- Persist snap set as a plain array of ids
    local snapIds
    if self.snap then
        snapIds = {}
        for otherId in pairs(self.snap) do
            snapIds[#snapIds + 1] = otherId
        end
    end

    EDM.db.char.windows[self.id] = {
        point = point,
        relPoint = relPoint,
        x = x,
        y = y,
        width = width,
        height = height,
        mode = self.mode,
        scale = self.frame:GetScale(),
        snap = snapIds,
        lockPos = self.lockPos,
    }

    -- Also save per-instance state into current profile so it persists across profile switches
    if EDM.db.profile then
        EDM.db.profile._windows = EDM.db.profile._windows or {}
        EDM.db.profile._windows[self.id] = {
            point = point,
            relPoint = relPoint,
            x = x,
            y = y,
            width = width,
            height = height,
            scale = self.frame:GetScale(),
            mode = self.mode,
        }
    end
end

-- Bar management

function Instance:GetBar(index)
    if self.bars[index] then
        return self.bars[index]
    end

    local bar = UI:GetBarFromPool()
    bar:SetParent(self.scrollChild)
    bar.instance = self
    self.bars[index] = bar
    return bar
end

function Instance:ClearBars()
    for i, bar in ipairs(self.bars) do
        bar:Hide()
        UI:ReturnBarToPool(bar)
    end
    wipe(self.bars)
    self.barCount = 0
end

function Instance:InvalidateBarCache()
    for _, bar in ipairs(self.bars) do
        bar._lastValue = nil
        bar._lastRank = nil
        bar._lastTopValue = nil
        bar._lastGuid = nil
        bar._lastPlainAmount = nil
        bar._lastCanFormat = nil
        bar._lastColorClass = nil
        bar._lastColorRank = nil
        bar._lastName = nil
        bar._lastClass = nil
        bar._lastSpecIcon = nil
    end
    self._lastBarCount = nil
    self._lastScrollStart = nil
    self._lastBarHeight = nil
    self._lastGrowDir = nil
end

-- Show/hide the "no data yet" placeholder (logo + hint) over the bar area.
-- Built lazily on first use; respects the display.emptyState setting (default on).
function Instance:ShowEmptyState(show)
    local enabled = not (EDM.db and EDM.db.profile.display and EDM.db.profile.display.emptyState == false)
    show = show and enabled
    if not show then
        if self._emptyState then self._emptyState:Hide() end
        return
    end
    if not self._emptyState then
        local parent = self.content or self.scrollChild or self.frame
        local es = CreateFrame("Frame", nil, parent)
        es:SetPoint("CENTER", 0, 4)
        es:SetSize(170, 58)
        es:EnableMouse(false)
        es.icon = es:CreateTexture(nil, "ARTWORK")
        es.icon:SetSize(30, 30)
        es.icon:SetPoint("TOP", 0, 0)
        -- The graph line icon, dimmed. This pointed at Textures\icon, a file
        -- that never shipped, and drew a blank square where the hint goes.
        es.icon:SetTexture("Interface\\AddOns\\EpicDamageMeter\\Textures\\btn_graph")
        es.icon:SetVertexColor(0.62, 0.66, 0.78, 1)
        es.icon:SetAlpha(0.45)
        es.text = es:CreateFontString(nil, "OVERLAY")
        SafeSetFont(es.text, LocaleFallbackFont(), 11, "OUTLINE")
        es.text:SetPoint("TOP", es.icon, "BOTTOM", 0, -6)
        es.text:SetTextColor(0.55, 0.58, 0.66, 0.9)
        es.text:SetShadowOffset(1, -1)
        es.text:SetShadowColor(0, 0, 0, 0.9)
        self._emptyState = es
    end
    -- Under Epic a small illustration instead of the dimmed graph icon, and
    -- a different one for a past segment with nothing in it: "waiting for
    -- combat" is not true there, the fight is over.
    local es = self._emptyState
    local isCurrent = (self.segmentIndex or 0) == 0
    if EDM.Nova and EDM.Nova.KitOn and EDM.Nova:KitOn() then
        es.icon:SetTexture("Interface\\AddOns\\EpicDamageMeter\\Textures\\" .. (isCurrent and "empty_wait" or "empty_nodata"))
        es.icon:SetVertexColor(1, 1, 1, 1)
        es.icon:SetAlpha(0.95)
        es.icon:SetSize(52, 52)
        es:SetSize(190, 84)
    else
        es.icon:SetTexture("Interface\\AddOns\\EpicDamageMeter\\Textures\\btn_graph")
        es.icon:SetVertexColor(0.62, 0.66, 0.78, 1)
        es.icon:SetAlpha(0.45)
        es.icon:SetSize(30, 30)
        es:SetSize(170, 58)
    end
    if isCurrent then
        es.text:SetText(L("Waiting for combat...") or "Waiting for combat...")
    else
        es.text:SetText(L("No data in this segment") or "No data in this segment")
    end
    es:Show()
end

-- Cached per-frame values (set once at top of UpdateBars, reused by all
-- SetBarData calls). MUST be declared above UpdateBars — a declaration
-- further down would make UpdateBars write to a global while readers see
-- the forever-nil local.
local _cachedPlayerName
local _cachedBarSettings
local _cachedDisplaySettings
local _cachedColorSettings

-- Simple-scalar display modes → the actor field that backs them.
local EXTRA_MODE_FIELD = {
    [C.DISPLAY_MODE.KILLING_BLOWS]        = "killCount",
    [C.DISPLAY_MODE.ABSORBED_HEALING]     = "healDenied",
    [C.DISPLAY_MODE.BUFF_UPTIME]          = "buffUptime",
    [C.DISPLAY_MODE.DEBUFF_UPTIME]        = "debuffUptime",
    [C.DISPLAY_MODE.VOIDZONE_DAMAGE]      = "damage",
    [C.DISPLAY_MODE.DAMAGE_TAKEN_BY_SPELL]= "damage",
    [C.DISPLAY_MODE.ENEMY_HEALING]        = "enemyHealingDone",
    [C.DISPLAY_MODE.OTHER_RESOURCES]      = "otherResourceGain",
    [C.DISPLAY_MODE.ALTERNATE_POWER]      = "alternatePowerGain",
    [C.DISPLAY_MODE.DEFENSIVE_COOLDOWNS]  = "defensiveCooldowns",
}

-- Tooltip data for the modes that used to fall through to the damage
-- breakdown. Hovering a bar in e.g. Potions described that player's DAMAGE,
-- with nothing indicating it was answering a different question than the one
-- the window was showing. The label comes from DISPLAY_MODE_NAMES, which is
-- already translated for the mode picker, so this needs no new locale keys.
--   field   : actor field holding the headline number
--   list    : optional per-spell table on the actor
--   listKey : which field of a list entry holds the value (default "count")
--   kind    : "count" | "time" | nil (nil = formatted number)
local SIMPLE_MODE_TOOLTIP = {
    [C.DISPLAY_MODE.POTIONS]                = { field = "potionsUsed",          kind = "count", list = "potionList" },
    [C.DISPLAY_MODE.CC_BREAKS]              = { field = "ccBreaks",             kind = "count" },
    [C.DISPLAY_MODE.RESURRECTS]             = { field = "resurrects",           kind = "count" },
    [C.DISPLAY_MODE.KILLING_BLOWS]          = { field = "killCount",            kind = "count" },
    [C.DISPLAY_MODE.DEFENSIVE_COOLDOWNS]    = { field = "defensiveCooldowns",   kind = "count", list = "defensiveCdSpells" },
    [C.DISPLAY_MODE.FRIENDLY_FIRE]          = { field = "friendlyFire" },
    [C.DISPLAY_MODE.HEALING_TAKEN]          = { field = "healingTaken" },
    [C.DISPLAY_MODE.OVERHEALING]            = { field = "overhealing" },
    [C.DISPLAY_MODE.ABSORBED_HEALING]       = { field = "healDenied" },
    [C.DISPLAY_MODE.ENEMY_HEALING]          = { field = "enemyHealingDone" },
    [C.DISPLAY_MODE.AVOIDABLE_DAMAGE_TAKEN] = { field = "avoidableDamageTaken" },
    [C.DISPLAY_MODE.OTHER_RESOURCES]        = { field = "otherResourceGain" },
    [C.DISPLAY_MODE.ALTERNATE_POWER]        = { field = "alternatePowerGain" },
    [C.DISPLAY_MODE.BUFF_UPTIME]            = { field = "buffUptime",   kind = "time", list = "buffUptimeSpells",   listKey = "uptime" },
    [C.DISPLAY_MODE.DEBUFF_UPTIME]          = { field = "debuffUptime", kind = "time", list = "debuffUptimeSpells", listKey = "uptime" },
}

-- NOTE: both of these live here, below `local Instance` and below the
-- cached-settings locals, on purpose. Defined further up the file they
-- would bind Instance and _cachedBarSettings as globals: the first raised
-- at load and killed everything after it in this file, the second just
-- silently read nil forever.
-- Resolve a spec icon for an actor: cached value first, then a direct lookup
-- for the local player (always reliable on Retail). Returns nil if unknown,
-- in which case callers fall back to the class icon.
-- Item level and Mythic+ score, formatted to sit behind the name on a bar.
--
-- Deliberately dim and compact: the bar is a ranking, the name and the number
-- at the right edge are what people read. This is reference material that
-- should be findable without competing for attention.
--
-- Returns "" when there is nothing to show — the library only knows players
-- who run it themselves, so most rows will legitimately have nothing.
-- Rebuild the column legend so it names exactly what the bars are showing.
-- Hard-coding the labels would have it lie the moment someone turns off the
-- total or the percentage.
-- Right-hand columns, in display order. Widths scale with the value font so
-- a larger font widens the columns instead of spilling into the neighbour.
UI.BAR_COLUMNS = { "total", "rate", "pct" }
UI.BAR_COLUMN_EM = { total = 4.4, rate = 5.8, pct = 4.2 }

-- Which columns are on, honouring the content toggles and the mode.
function UI:ActiveBarColumns(mode)
    local b = (EDM.db and EDM.db.profile.bars) or {}
    local out = {}
    if b.showValue ~= false then out[#out + 1] = "total" end
    if b.showPerSecond ~= false then out[#out + 1] = "rate" end
    if b.showPercent ~= false then out[#out + 1] = "pct" end
    return out
end

-- Position the columns right-to-left and return the x offset of the leftmost
-- one, so the name knows where it has to stop and the header knows where each
-- label belongs.
function UI:LayoutBarColumns(bar, fontPath, size, flags)
    if not bar.cols then return nil end
    local active, isActive = self:ActiveBarColumns(), {}
    for _, k in ipairs(active) do isActive[k] = true end

    local prev, leftmost = nil, nil
    for i = #active, 1, -1 do
        local key = active[i]
        local fs = bar.cols[key]
        if fs then
            local w = math.floor(size * (UI.BAR_COLUMN_EM[key] or 4))
            fs:SetWidth(w)
            if fontPath then SafeSetFont(fs, fontPath, size, flags) end
            fs:ClearAllPoints()
            if prev then
                fs:SetPoint("RIGHT", prev, "LEFT", -4, 0)
            else
                fs:SetPoint("RIGHT", bar, "RIGHT", -5, 0)
            end
            fs:Show()
            prev = fs
            leftmost = fs
        end
    end
    for key, fs in pairs(bar.cols) do
        if not isActive[key] then fs:Hide() end
    end

    -- The old single value string is superseded; keep the object so skin and
    -- settings code that still references it stays harmless.
    if bar.valueText then bar.valueText:SetText("") ; bar.valueText:Hide() end
    return leftmost
end

function Instance:UpdateColumnHeader()
    local h = self.columnHeader
    if not h then return end

    local b = (EDM.db and EDM.db.profile.bars) or {}
    if b.showColumnHeader == false then h:Hide(); return end
    h:Show()

    -- Same font as the bars, two points down so it reads as a label.
    local skin = Skins and Skins:Get() or nil
    local skinBar = (skin and skin.bar) or {}
    local fontPath = LSM:Fetch("font", b.font or C.DEFAULT_FONT_NAME) or skinBar.font or LocaleFallbackFont()
    local valueSize = b.valueFontSize or ((b.fontSize or skinBar.fontSize or 11) - 1)
    local headSize = math.max(8, valueSize - 1)
    local flags = b.fontFlags or skinBar.fontFlags or "OUTLINE"
    h:SetHeight(headSize + 5)

    -- One label per column, each the exact width of the column beneath it and
    -- anchored in the same right-to-left chain. Built from the same list the
    -- bars use, so a label can never end up over the wrong column.
    h.cols = h.cols or {}
    local isHeal = (self.mode == C.DISPLAY_MODE.HEALING_DONE or self.mode == C.DISPLAY_MODE.HPS
                    or self.mode == C.DISPLAY_MODE.HEALING_TAKEN)
    local labels = {
        total = L("Total") or "Total",
        rate  = isHeal and "HPS" or "DPS",
        pct   = "%",
    }

    local active, isActive = UI:ActiveBarColumns(), {}
    for _, k in ipairs(active) do isActive[k] = true end

    local prev, leftmost = nil, nil
    for i = #active, 1, -1 do
        local key = active[i]
        local fs = h.cols[key]
        if not fs then
            fs = h:CreateFontString(nil, "OVERLAY")
            fs:SetJustifyH("RIGHT")
            fs:SetWordWrap(false)
            h.cols[key] = fs
        end
        SafeSetFont(fs, fontPath, headSize, flags)
        fs:SetTextColor(0.50, 0.55, 0.64, 1)
        fs:SetWidth(math.floor(valueSize * (UI.BAR_COLUMN_EM[key] or 4)))
        fs:SetText(labels[key] or key)
        fs:ClearAllPoints()
        if prev then
            fs:SetPoint("RIGHT", prev, "LEFT", -4, 0)
        else
            fs:SetPoint("RIGHT", -5, 0)
        end
        fs:Show()
        prev = fs
        leftmost = fs
    end
    for key, fs in pairs(h.cols) do
        if not isActive[key] then fs:Hide() end
    end

    -- "Player" sits over where a bar's name starts. That offset depends on
    -- icon size, rank width and the skin, so measure a rendered bar rather
    -- than recompute arithmetic that would drift from it.
    local xoff = 6
    local ref = self.bars and self.bars[1]
    if ref and ref.nameText then
        local barLeft, nameLeft = ref:GetLeft(), ref.nameText:GetLeft()
        -- A name holding a secret text measures as a secret: keep the default.
        local secretLeft = issecretvalue and (issecretvalue(barLeft) or issecretvalue(nameLeft))
        if not secretLeft and barLeft and nameLeft and nameLeft > barLeft then xoff = nameLeft - barLeft end
    end
    SafeSetFont(h.left, fontPath, headSize, flags)
    h.left:SetTextColor(0.50, 0.55, 0.64, 1)
    -- The locale table keys this as "PLAYER"; "Player" never matched, so the
    -- header stayed English in every language.
    h.left:SetText(L("PLAYER") or "Player")
    h.left:ClearAllPoints()
    h.left:SetPoint("LEFT", xoff, 0)
    if leftmost then h.left:SetPoint("RIGHT", leftmost, "LEFT", -6, 0) end
    h.left:SetJustifyH("LEFT")

    -- The old single right-hand label is replaced by the per-column ones.
    if h.right then h.right:SetText(""); h.right:Hide() end
end


function Instance:UpdateBars()
    if not self.frame then return end

    -- Get segment based on segmentIndex
    local segment
    if self.segmentIndex == -1 then
        segment = DB.Data.overallSegment
    elseif self.segmentIndex > 0 then
        segment = DB.Data.segments and DB.Data.segments[self.segmentIndex]
    else
        segment = DB.Data.currentSegment
    end

    if not segment then self:ShowEmptyState(true); return end

    -- Get sorted actors
    local actors = DB:GetSortedActors(segment, self.mode)
    local duration = DB:GetSegmentDuration(segment)
    if duration == 0 then duration = 1 end

    -- Calculate totals
    local total, topValue = self:CalculateTotals(actors, segment, duration)

    -- Update bar count (don't clear, reuse)
    local maxBars = (EDM.db and EDM.db.profile.display.maxBars) or 25
    local barCount = math.min(#actors, maxBars)

    -- Populate cached settings ONCE per update cycle (used by all SetBarData calls)
    _cachedPlayerName = UnitName("player")
    _cachedBarSettings = EDM.db and EDM.db.profile.bars or {}
    _cachedDisplaySettings = EDM.db and EDM.db.profile.display or {}
    _cachedColorSettings = EDM.db and EDM.db.profile.colors or {}

    -- "My Bar First": the setting existed and was saved, but nothing ever
    -- read it. Your own row goes to the top; its rank number stays your real
    -- rank, so first place is still told apart from "listed first".
    local ranks = {}
    for i, a in ipairs(actors) do ranks[a] = i end
    if _cachedBarSettings.myBarFirst and #actors > 1 and self.mode ~= C.DISPLAY_MODE.DEATHS then
        local me = UnitGUID("player")
        for i = 2, #actors do
            if actors[i].guid == me then
                table.insert(actors, 1, table.remove(actors, i))
                break
            end
        end
    end

    -- Update existing bars or create new ones
    for i = 1, barCount do
        local bar = self:GetBar(i)
        local actor = actors[i]
        self:SetBarData(bar, actor, ranks[actor] or i, topValue, duration, total)
        bar:Show()
    end

    -- Hide unused bars
    for i = barCount + 1, #self.bars do
        if self.bars[i] then
            self.bars[i]:Hide()
        end
    end

    self.barCount = barCount
    self:ShowEmptyState(barCount == 0)

    -- Layout without resetting scroll
    self:LayoutBars()

    -- Update status bar (with font guard for Classic/TBC)
    if self.statusBar.time and not self.statusBar.time:GetFont() then
        local fb = DEFAULT_FONT_PATH
        pcall(self.statusBar.time.SetFont,  self.statusBar.time,  fb, 8, "OUTLINE")
        if self.statusBar.total then
            pcall(self.statusBar.total.SetFont, self.statusBar.total, fb, 8, "OUTLINE")
        end
        if self.statusBar.playerInfo then
            pcall(self.statusBar.playerInfo.SetFont, self.statusBar.playerInfo, fb, 8, "OUTLINE")
        end
    end
    local showDuration = EDM.db and EDM.db.profile.display.showDuration ~= false
    if showDuration then
        self.statusBar.time:SetText(UI.CLOCK_ICON .. "  " .. Utils.FormatTime(duration))
    else
        self.statusBar.time:SetText("")
    end
    local showCurrentDPS = EDM.db and EDM.db.profile.display.showCurrentDPS ~= false
    if showCurrentDPS then
        local isDPSMode = (self.mode == C.DISPLAY_MODE.DPS or self.mode == C.DISPLAY_MODE.HPS)
        local label = "|cff8890a0" .. (L("Total:") or "Total:") .. "|r"
        if isDPSMode then
            self.statusBar.total:SetText(label .. " " .. Utils.FormatNumber(total) .. "/s")
        else
            self.statusBar.total:SetText(label .. " " .. Utils.FormatNumber(total))
        end
    else
        self.statusBar.total:SetText("")
    end

    -- Feed graph data (Classic/out-of-combat path — total is a real number)
    local isModeHeal = (self.mode == C.DISPLAY_MODE.HEALING_DONE or self.mode == C.DISPLAY_MODE.HPS)
    local isDPSMode = (self.mode == C.DISPLAY_MODE.DPS or self.mode == C.DISPLAY_MODE.HPS)
    local graphVal = isDPSMode and total or (duration > 0 and total / duration or 0)
    if isModeHeal then
        EDM.UI._graphHPS = graphVal
    else
        EDM.UI._graphDPS = graphVal
    end
end

function Instance:CalculateTotals(actors, segment, duration)
    local total = 0
    local topValue = 0

    if self.mode == C.DISPLAY_MODE.DAMAGE_DONE then
        total = segment.totalDamage or 0
        for _, actor in ipairs(actors) do
            if (actor.damage or 0) > topValue then topValue = actor.damage end
        end
    elseif self.mode == C.DISPLAY_MODE.DPS then
        -- DPS mode: total and topValue are per-second values
        total = (segment.totalDamage or 0) / duration
        for _, actor in ipairs(actors) do
            local val = (actor.damage or 0) / duration
            if val > topValue then topValue = val end
        end
    elseif self.mode == C.DISPLAY_MODE.HEALING_DONE then
        total = segment.totalHealing or 0
        for _, actor in ipairs(actors) do
            if (actor.healing or 0) > topValue then topValue = actor.healing end
        end
    elseif self.mode == C.DISPLAY_MODE.HPS then
        -- HPS mode: total and topValue are per-second values
        total = (segment.totalHealing or 0) / duration
        for _, actor in ipairs(actors) do
            local val = (actor.healing or 0) / duration
            if val > topValue then topValue = val end
        end
    elseif self.mode == C.DISPLAY_MODE.DAMAGE_TAKEN or self.mode == C.DISPLAY_MODE.ENEMY_DAMAGE_TAKEN then
        for _, actor in ipairs(actors) do
            total = total + (actor.damageTaken or 0)
            if (actor.damageTaken or 0) > topValue then topValue = actor.damageTaken end
        end
    elseif self.mode == C.DISPLAY_MODE.HEALING_TAKEN then
        for _, actor in ipairs(actors) do
            total = total + (actor.healingTaken or 0)
            if (actor.healingTaken or 0) > topValue then topValue = actor.healingTaken end
        end
    elseif self.mode == C.DISPLAY_MODE.CC_BREAKS then
        for _, actor in ipairs(actors) do
            total = total + (actor.ccBreaks or 0)
            if (actor.ccBreaks or 0) > topValue then topValue = actor.ccBreaks end
        end
    elseif self.mode == C.DISPLAY_MODE.RESURRECTS then
        for _, actor in ipairs(actors) do
            total = total + (actor.resurrects or 0)
            if (actor.resurrects or 0) > topValue then topValue = actor.resurrects end
        end
    elseif self.mode == C.DISPLAY_MODE.FRIENDLY_FIRE then
        for _, actor in ipairs(actors) do
            total = total + (actor.friendlyFire or 0)
            if (actor.friendlyFire or 0) > topValue then topValue = actor.friendlyFire end
        end
    elseif self.mode == C.DISPLAY_MODE.DEATHS then
        for _, actor in ipairs(actors) do
            total = total + (actor.deaths or 0)
            if (actor.deaths or 0) > topValue then topValue = actor.deaths end
        end
    elseif self.mode == C.DISPLAY_MODE.INTERRUPTS then
        for _, actor in ipairs(actors) do
            total = total + (actor.interrupts or 0)
            if (actor.interrupts or 0) > topValue then topValue = actor.interrupts end
        end
    elseif self.mode == C.DISPLAY_MODE.DISPELS then
        for _, actor in ipairs(actors) do
            total = total + (actor.dispels or 0)
            if (actor.dispels or 0) > topValue then topValue = actor.dispels end
        end
    elseif self.mode == C.DISPLAY_MODE.ABSORBS then
        for _, actor in ipairs(actors) do
            total = total + (actor.absorbs or 0)
            if (actor.absorbs or 0) > topValue then topValue = actor.absorbs end
        end
    elseif self.mode == C.DISPLAY_MODE.OVERHEALING then
        for _, actor in ipairs(actors) do
            total = total + (actor.overhealing or 0)
            if (actor.overhealing or 0) > topValue then topValue = actor.overhealing end
        end
    elseif self.mode == C.DISPLAY_MODE.THREAT then
        -- Defence-in-depth: pcall around the comparison so a stray
        -- SecretValue actor.threat (post-Threat-module-bug) can't taint
        -- the whole bar render. Wash through tonumber to strip SecretValue wrapper.
        for _, actor in ipairs(actors) do
            local raw = actor.threat
            if raw then
                local t = tonumber(tostring(raw)) or 0
                total = total + t
                if t > topValue then topValue = t end
            end
        end
    elseif self.mode == C.DISPLAY_MODE.AVOIDABLE_DAMAGE_TAKEN then
        for _, actor in ipairs(actors) do
            local v = actor.avoidableDamageTaken or 0
            total = total + v
            if v > topValue then topValue = v end
        end
    elseif self.mode == C.DISPLAY_MODE.POTIONS then
        for _, actor in ipairs(actors) do
            local v = actor.potionsUsed or 0
            total = total + v
            if v > topValue then topValue = v end
        end
    elseif self.mode == C.DISPLAY_MODE.CASTS then
        for _, actor in ipairs(actors) do
            local v = actor.casts or 0
            total = total + v
            if v > topValue then topValue = v end
        end
    elseif C.RESOURCE_MODE_POWER and C.RESOURCE_MODE_POWER[self.mode] then
        local pt = C.RESOURCE_MODE_POWER[self.mode]
        for _, actor in ipairs(actors) do
            local v = (actor.resourceByType and actor.resourceByType[pt]) or 0
            total = total + v
            if v > topValue then topValue = v end
        end
    elseif EXTRA_MODE_FIELD[self.mode] then
        local field = EXTRA_MODE_FIELD[self.mode]
        for _, actor in ipairs(actors) do
            local v = actor[field] or 0
            total = total + v
            if v > topValue then topValue = v end
        end
    end

    if total == 0 then total = 1 end
    if topValue == 0 then topValue = 1 end

    return total, topValue
end

-- Set bar value with optional smooth animation
local function SetBarValue(bar, value, useAnimation, animSpeed)
    bar.statusBar:SetMinMaxValues(0, 1)
    if useAnimation then
        bar._animTarget = value
        bar._animSpeed = animSpeed or 0.3
        bar._animating = true
    else
        bar._animating = false
        bar._animCurrent = value
        bar.statusBar:SetValue(value)
    end
end

function Instance:SetBarData(bar, actor, rank, topValue, duration, total)
    bar.actorData = actor

    -- Defensive font guard: TBC/Classic clients can silently fail SetFont,
    -- leaving FontStrings with no font.  Detect via GetFont() returning nil
    -- and force the known-good fallback before any SetText call.
    if bar.nameText and not bar.nameText:GetFont() then
        local fb = DEFAULT_FONT_PATH
        pcall(bar.nameText.SetFont, bar.nameText, fb, 10, "OUTLINE")
        pcall(bar.valueText.SetFont, bar.valueText, fb,  9, "OUTLINE")
        pcall(bar.rankText.SetFont,  bar.rankText,  fb,  8, "OUTLINE")
    end

    -- Get value based on mode
    local value = 0
    local perSecond = 0

    -- Per-actor time for DPS/HPS ("activity time" when enabled, else the
    -- whole-segment duration — WCL parity). Damage modes use damage activity,
    -- healing modes use healing activity (different idle thresholds).
    local rateTime = duration
    if EDM.db and EDM.db.profile.display and EDM.db.profile.display.useActivityTime then
        local isHealRate = (self.mode == C.DISPLAY_MODE.HEALING_DONE or self.mode == C.DISPLAY_MODE.HPS)
        local t = isHealRate and (actor.activeTimeHeal or 0) or (actor.activeTime or 0)
        if t > 0 then rateTime = t end
    end

    if self.mode == C.DISPLAY_MODE.DAMAGE_DONE then
        value = actor.damage or 0
        perSecond = value / rateTime
    elseif self.mode == C.DISPLAY_MODE.DPS then
        value = (actor.damage or 0) / rateTime
        perSecond = value
    elseif self.mode == C.DISPLAY_MODE.HEALING_DONE then
        value = actor.healing or 0
        perSecond = value / rateTime
    elseif self.mode == C.DISPLAY_MODE.HPS then
        value = (actor.healing or 0) / rateTime
        perSecond = value
    elseif self.mode == C.DISPLAY_MODE.DAMAGE_TAKEN or self.mode == C.DISPLAY_MODE.ENEMY_DAMAGE_TAKEN then
        value = actor.damageTaken or 0
    elseif self.mode == C.DISPLAY_MODE.HEALING_TAKEN then
        value = actor.healingTaken or 0
    elseif self.mode == C.DISPLAY_MODE.CC_BREAKS then
        value = actor.ccBreaks or 0
    elseif self.mode == C.DISPLAY_MODE.DEATHS then
        value = actor.deaths or 0
    elseif self.mode == C.DISPLAY_MODE.INTERRUPTS then
        value = actor.interrupts or 0
    elseif self.mode == C.DISPLAY_MODE.DISPELS then
        value = actor.dispels or 0
    elseif self.mode == C.DISPLAY_MODE.ABSORBS then
        value = actor.absorbs or 0
    elseif self.mode == C.DISPLAY_MODE.OVERHEALING then
        value = actor.overhealing or 0
    elseif self.mode == C.DISPLAY_MODE.THREAT then
        value = actor.threat or 0
    elseif self.mode == C.DISPLAY_MODE.CASTS then
        value = actor.casts or 0
    elseif self.mode == C.DISPLAY_MODE.RESURRECTS then
        value = actor.resurrects or 0
    elseif self.mode == C.DISPLAY_MODE.FRIENDLY_FIRE then
        value = actor.friendlyFire or 0
    elseif C.RESOURCE_MODE_POWER and C.RESOURCE_MODE_POWER[self.mode] then
        value = (actor.resourceByType and actor.resourceByType[C.RESOURCE_MODE_POWER[self.mode]]) or 0
    elseif self.mode == C.DISPLAY_MODE.KILLING_BLOWS then
        value = actor.killCount or 0
    elseif self.mode == C.DISPLAY_MODE.ABSORBED_HEALING then
        value = actor.healDenied or 0
    elseif self.mode == C.DISPLAY_MODE.BUFF_UPTIME then
        value = actor.buffUptime or 0
    elseif self.mode == C.DISPLAY_MODE.DEBUFF_UPTIME then
        value = actor.debuffUptime or 0
    elseif self.mode == C.DISPLAY_MODE.VOIDZONE_DAMAGE then
        value = actor.damage or 0
    elseif self.mode == C.DISPLAY_MODE.DAMAGE_TAKEN_BY_SPELL then
        value = actor.damage or 0
    elseif self.mode == C.DISPLAY_MODE.ENEMY_HEALING then
        value = actor.enemyHealingDone or 0
    elseif self.mode == C.DISPLAY_MODE.OTHER_RESOURCES then
        value = actor.otherResourceGain or 0
    elseif self.mode == C.DISPLAY_MODE.ALTERNATE_POWER then
        value = actor.alternatePowerGain or 0
    elseif self.mode == C.DISPLAY_MODE.DEFENSIVE_COOLDOWNS then
        value = actor.defensiveCooldowns or 0
    end

    -- === NAME (with nickname support) — always check, even if value unchanged ===
    local actorName = actor.name or ""
    local displayName = Utils.GetDisplayName(actorName, actor.guid) or actorName or "Unknown"
    if displayName == "" then displayName = "Unknown" end
    if bar._lastName ~= displayName then
        bar._lastName = displayName
        local r2, g2, b2 = Utils.GetClassColor(actor.class)
        local cs = _cachedColorSettings or (EDM.db and EDM.db.profile.colors) or {}
        if cs.classColorText then
            bar.nameText:SetText(string.format("|cff%02x%02x%02x", r2*255, g2*255, b2*255) .. displayName .. "|r")
        else
            bar.nameText:SetText(displayName)
        end
    end

    -- === DIRTY CHECK: Skip remaining GPU work if value+rank unchanged ===
    -- The share column depends on the total and the rate column on the
    -- fight's duration, and neither moves `value`: a player who stopped
    -- dealing damage kept a frozen "(12.3k)" rate and a stale percent while
    -- everyone else's numbers grew. Both are part of the key now. Out of
    -- combat all of them hold still, so the skip still pays off there.
    if bar._lastValue == value and bar._lastRank == rank and bar._lastTopValue == topValue
       and bar._lastTotal == total and bar._lastPerSecond == perSecond then
        bar.rank = rank
        return
    end
    bar._lastValue = value
    bar._lastRank = rank
    bar._lastTopValue = topValue
    bar._lastTotal = total
    bar._lastPerSecond = perSecond
    bar.rank = rank

    -- Calculate percentage relative to top player (for bar width)
    local percent = topValue > 0 and (value / topValue) or 0
    local barSettings = _cachedBarSettings or (EDM.db and EDM.db.profile.bars) or {}
    local useAnim = barSettings.animation ~= false
    local animSpeed = barSettings.animationSpeed or 0.3
    SetBarValue(bar, percent, useAnim, animSpeed)

    -- Percent type, as in the reference: 1 = share of the total (default),
    -- 2 = relative to the top player.
    local percentOfTotal
    if EDM.db and EDM.db.profile.display and EDM.db.profile.display.percentType == 2 then
        percentOfTotal = topValue > 0 and ((value / topValue) * 100) or 0
    else
        percentOfTotal = total > 0 and ((value / total) * 100) or 0
    end
    -- Threat mode: show scaled percent from the API (100 = aggro threshold)
    -- instead of % of summed threat, to match Tiny Threat conventions.
    if self.mode == C.DISPLAY_MODE.THREAT then
        percentOfTotal = actor.threatPercent or 0
    -- Uptime modes: percent of the FIGHT, not a share of your own auras.
    -- A share is close to meaningless here — five debuffs each at 100%
    -- uptime would read 20% apiece. The reference meter divides uptime by
    -- combat time for exactly this reason, so a debuff held on the boss all
    -- fight reads ~100%.
    elseif self.mode == C.DISPLAY_MODE.BUFF_UPTIME or self.mode == C.DISPLAY_MODE.DEBUFF_UPTIME then
        local secs = tonumber(tostring(value)) or 0
        percentOfTotal = duration > 0 and (secs / duration * 100) or 0
        if percentOfTotal > 100 then percentOfTotal = 100 end
    end

    -- Use cached settings (set once per UpdateBars cycle, not per bar)
    local barSettings = _cachedBarSettings or (EDM.db and EDM.db.profile.bars) or {}
    local displaySettings = _cachedDisplaySettings or (EDM.db and EDM.db.profile.display) or {}
    local showRank = barSettings.showRank ~= false
    local showValue = barSettings.showValue ~= false
    local showPerSecond = barSettings.showPerSecond ~= false
    local showPercent = barSettings.showPercent ~= false
    local showIcon = barSettings.showIcon ~= false
    local numberFormat = displaySettings.numberFormat or "SHORT"

    -- Set color (only when class or rank actually changed — avoids GPU SetStatusBarColor/SetColorTexture)
    local r, g, b = Utils.GetClassColor(actor.class)
    local colorSettings = _cachedColorSettings or (EDM.db and EDM.db.profile.colors) or {}
    local useClassColorBars = colorSettings.classColorBars ~= false
    -- Coerce threatIsTank to a strict Lua boolean before the `and` test
    -- so a stray SecretValue here can never poison the expression.
    local _isTank = (actor.threatIsTank == true)
    local threatStatusKey = (self.mode == C.DISPLAY_MODE.THREAT)
        and ((_isTank and 99) or (actor.threatStatus or 0))
        or nil
    local classOrRankChanged = (bar._lastColorClass ~= actor.class
        or bar._lastColorRank ~= rank
        or bar._lastThreatKey ~= threatStatusKey)
    if classOrRankChanged then
        bar._lastThreatKey = threatStatusKey
        bar._lastColorClass = actor.class
        bar._lastColorRank = rank
        local threatColorOverride = nil
        if self.mode == C.DISPLAY_MODE.THREAT and EDM.Modules and EDM.Modules.Threat then
            local tr, tg, tb = EDM.Modules.Threat:GetStatusColor(actor.threatStatus or 0, _isTank)
            if tr then threatColorOverride = { tr, tg, tb } end
        end

        -- Optional: color bars by the actor's dominant spell school instead of
        -- class (display.colorBySchool). Uses the per-school damage tally.
        local schoolColor
        if displaySettings.colorBySchool and actor.schools then
            local bestSchool, bestVal = nil, 0
            for s, v in pairs(actor.schools) do
                if v > bestVal then bestVal, bestSchool = v, s end
            end
            schoolColor = bestSchool and C.SCHOOL_COLORS and C.SCHOOL_COLORS[bestSchool]
        end

        if threatColorOverride then
            bar.statusBar:SetStatusBarColor(threatColorOverride[1], threatColorOverride[2], threatColorOverride[3], 0.95)
        elseif schoolColor then
            bar.statusBar:SetStatusBarColor(schoolColor.r, schoolColor.g, schoolColor.b, 0.9)
        elseif colorSettings.useRankColors and rank <= 3 and (colorSettings.rankColors or {})[rank] then
            -- "Use Rank Colors" (gold / silver / bronze for the top three)
            -- used to act only with "Class Color Bars" switched off, so with
            -- the default settings turning it on changed nothing.
            local rc = colorSettings.rankColors[rank]
            bar.statusBar:SetStatusBarColor(rc.r, rc.g, rc.b, 1)
        elseif useClassColorBars then
            bar.statusBar:SetStatusBarColor(r, g, b, 0.9)
        else
            local rankColors = colorSettings.rankColors or {}
            if colorSettings.useRankColors and rankColors[rank] then
                local rc = rankColors[rank]
                bar.statusBar:SetStatusBarColor(rc.r, rc.g, rc.b, 1)
            else
                -- Use fixed bar fill color from settings
                local bc = barSettings.barColor or {r=0.3, g=0.3, b=0.7, a=1}
                bar.statusBar:SetStatusBarColor(bc.r, bc.g, bc.b, bc.a or 1)
            end
        end

        -- Bar background (class tint / zebra / self-highlight)
        local isPlayer = Utils.IsSameName(actor.name, _cachedPlayerName or UnitName("player"))
        UI:ApplyBarBackground(bar, r, g, b, rank, isPlayer)

        -- Edge Display: class-colored border
        if bar._edmUseClassBorder and bar._edmBorder then
            bar._edmBorder:SetBackdropBorderColor(r, g, b, 0.8)
        end
    end

    if showRank then
        if bar._edmRankDot then
            bar.rankText:SetText("\226\151\143") -- ● dot
        else
            bar.rankText:SetText(rank)
        end
    else
        bar.rankText:SetText("")
    end

    -- Top-rank gold accent (#1 performer)
    UI:ApplyTopRank(bar, rank)

    -- Value text
    -- Format: "400k (20k DPS) 100%" for Damage Done / Healing Done
    --         "20k/s 100%" for DPS / HPS mode
    --         "400k 100%" for other modes
    local isCountMode = (self.mode == C.DISPLAY_MODE.DEATHS or self.mode == C.DISPLAY_MODE.INTERRUPTS or
       self.mode == C.DISPLAY_MODE.DISPELS or self.mode == C.DISPLAY_MODE.CC_BREAKS or
       self.mode == C.DISPLAY_MODE.CASTS or self.mode == C.DISPLAY_MODE.RESURRECTS or
       self.mode == C.DISPLAY_MODE.KILLING_BLOWS or self.mode == C.DISPLAY_MODE.DEFENSIVE_COOLDOWNS)
    local isTimeMode = (self.mode == C.DISPLAY_MODE.BUFF_UPTIME or self.mode == C.DISPLAY_MODE.DEBUFF_UPTIME)
    local isDamageDone = (self.mode == C.DISPLAY_MODE.DAMAGE_DONE or self.mode == C.DISPLAY_MODE.DPS)
    local isHealingDone = (self.mode == C.DISPLAY_MODE.HEALING_DONE or self.mode == C.DISPLAY_MODE.HPS)
    local isDPSMode = (self.mode == C.DISPLAY_MODE.DPS or self.mode == C.DISPLAY_MODE.HPS)

    -- Three independent parts — total, rate, share — exactly like the
    -- reference meter's three right-text toggles. Turning the total off
    -- leaves the rate as the only number on the bar, which is what people
    -- who watch DPS rather than cumulative damage want.
    --
    -- No per-part tinting either: every number uses the configured value
    -- text color, as the reference paints all of a row's right-hand texts
    -- with one color. Dimming the rate made DPS the hardest number to read
    -- and silently overrode the user's own color setting.
    local col = bar.cols or {}
    local function setCol(key, text) if col[key] then col[key]:SetText(text or "") end end

    local totalText = ""
    if showValue then
        if actor.isDeathRow then
            -- One row = one death. A "1" would say nothing; the useful fact is
            -- WHEN it happened, which is what the reference puts on the row.
            -- Falls back to the death's ordinal for segments recorded before
            -- the wall-clock anchor existed.
            if actor._deathAt and actor._deathAt >= 0 then
                totalText = Utils.FormatTime(actor._deathAt)
            else
                totalText = "#" .. tostring(actor._deathIndex or 1)
            end
        elseif isCountMode then
            totalText = string.format("%d", value)
        elseif isTimeMode then
            totalText = Utils.FormatTime(value)
        elseif isDPSMode then
            local totalVal = (self.mode == C.DISPLAY_MODE.DPS) and (actor.damage or 0) or (actor.healing or 0)
            totalText = Utils.FormatNumber(totalVal, numberFormat)
        else
            totalText = Utils.FormatNumber(value, numberFormat)
        end
    end
    setCol("total", totalText)

    -- The rate column carries its own label, so the header says only DPS/HPS.
    if showPerSecond and (isDamageDone or isHealingDone) then
        setCol("rate", Utils.FormatNumber(perSecond, numberFormat))
    else
        setCol("rate", "")
    end
    setCol("pct", showPercent and string.format("%.1f%%", percentOfTotal) or "")

    -- Icon: prefer the actor's spec icon (Retail) over the generic class icon,
    -- falling back to the class icon when the spec is unknown.
    local actorClass = actor.class or "UNKNOWN"
    local specIcon = UI:ResolveSpecIcon(actor)
    if bar._lastClass ~= actorClass or bar._lastSpecIcon ~= specIcon then
        bar._lastClass = actorClass
        bar._lastSpecIcon = specIcon
        if specIcon and specIcon > 0 then
            bar.icon:SetTexture(specIcon)
        else
            bar.icon:SetTexture(Utils.GetClassIcon(actorClass))
        end
    end
    bar.icon:SetShown(showIcon)

    -- Everything below caches Blizzard-session spell rows for the tooltip.
    -- Clients that render from the combat log never fill that cache (the
    -- tooltip reads the database directly), so they skip the per-bar key
    -- string and the cache bookkeeping on every refresh.
    if not EDM.useMeterAPI then return end

    -- Cache spell data from C_DamageMeter for tooltip.
    -- IMPORTANT: bars are pooled and recycled across actors/modes. Keep a
    -- composite cache key so the tooltip can't serve stale data.
    --   guid + mode + segmentIndex covers actor / mode / window switches.
    --   blzSessionId covers combat boundaries: a new pull keeps segmentIndex
    --   at 0 (still "current") but Blizzard hands us a fresh session ID,
    --   so without this the bar tooltip still showed spells from the last
    --   fight. That's what caused "tracker says 1.3M / tooltip sums to
    --   3.6M" — the tooltip was reading the previous combat session.
    -- SecretValue-safe: tostring on a secret returns a secret string; any
    -- subsequent == compare with bar._cachedKey would taint execution.
    local function _plain(v, fallback)
        if v == nil then return fallback end
        if issecretvalue and issecretvalue(v) then return fallback end
        return tostring(v)
    end
    local cacheKey = string.format("%s|%s|%s|%s",
        _plain(actor.guid, nil) or _plain(actor.name, nil) or (bar.plainGUID and tostring(bar.plainGUID)) or "?",
        _plain(self.mode, "?"),
        _plain(self.segmentIndex, "?"),
        _plain(self._blzSessionId or (EDM.Core and EDM.Core.latestBlzSessionId), "?"))
    local cached = bar._cachedKey
    local cachedIsSecret = issecretvalue and cached and issecretvalue(cached)
    if cached and (cachedIsSecret or cached ~= cacheKey) then
        bar._cachedSpells = nil
        bar._cachedKey = cacheKey
    elseif not cached then
        bar._cachedKey = cacheKey
    end

    local needsSpellFetch = not bar._cachedSpells or #bar._cachedSpells == 0
    if not needsSpellFetch and bar._cachedSpells and C_Spell and C_Spell.GetSpellInfo then
        for _, csp in ipairs(bar._cachedSpells) do
            if csp._unresolved and csp.spellID then
                local spellInfo = C_Spell.GetSpellInfo(csp.spellID)
                if spellInfo then
                    csp.name = spellInfo.name
                    csp.icon = spellInfo.iconID or csp.icon
                    csp._unresolved = false
                else
                    needsSpellFetch = true
                    break
                end
            end
        end
    end
    -- Retail only: some Classic-family clients (MoP/Wrath share the Retail
    -- engine) DO expose C_DamageMeter, but their bars render from the CLEU
    -- database — mixing in Blizzard-session spell data made the tooltip show
    -- session-wide totals (e.g. 5.2M) while the bar showed the current fight
    -- (140K). On non-Retail, always use the database breakdown.
    if EDM.useMeterAPI and C_DamageMeter and C_DamageMeter.GetCombatSessionSourceFromType and actor.guid
       and needsSpellFetch
       and not (issecretvalue and issecretvalue(actor.guid)) then
        local DMT = Enum and Enum.DamageMeterType or {}
        local enumTypes  -- list of enums to merge (healing pulls in absorbs)
        if self.mode == C.DISPLAY_MODE.DAMAGE_DONE or self.mode == C.DISPLAY_MODE.DPS then
            enumTypes = { DMT.DamageDone or 0 }
        elseif self.mode == C.DISPLAY_MODE.HEALING_DONE or self.mode == C.DISPLAY_MODE.HPS then
            -- v2.4.27: the reference meter shows shield-style absorbs (Power Word:
            -- Shield etc.) in the healing breakdown. Query both
            -- HealingDone and Absorbs enums and merge the spell lists
            -- by spellID so absorb spells appear in the tooltip
            -- alongside actual heals.
            enumTypes = { DMT.HealingDone or 2, DMT.Absorbs or 4 }
        end
        if enumTypes then
            local DST = Enum and Enum.DamageMeterSessionType or {}
            local sessionType = DST.Current or 1
            if self.segmentIndex == -1 then
                sessionType = DST.Overall or 0
            end

            -- Gather raw spell rows from each enum, then merge + sort by
            -- amount desc. Each enum's combatSpells is already sorted by
            -- amount, but merging two enums (e.g. heals + absorbs)
            -- breaks that ordering — a big absorb shouldn't drop below
            -- a small heal just because the API returned heals first.
            local merged = {}   -- key → row
            local unkeyable = 0
            local apiGUID = (EDM.Core and EDM.Core.ResolveActorGUID
                and EDM.Core:ResolveActorGUID(actor)) or actor.guid
            for _, enumType in ipairs(enumTypes) do
                local spOk, spellSource = pcall(C_DamageMeter.GetCombatSessionSourceFromType, sessionType, enumType, apiGUID, nil)
                if spOk and spellSource and spellSource.combatSpells then
                    for _, sp in ipairs(spellSource.combatSpells) do
                        -- spellID is a SecretValue in PvP, and a secret cannot
                        -- be used as a table key at all — indexing with one
                        -- raises rather than simply missing.
                        local id = sp.spellID
                        local key
                        if id ~= nil and not (issecretvalue and issecretvalue(id)) then
                            key = id
                        else
                            -- Byte-rebuild can still recover the real id, which
                            -- keeps the same spell merged across both enums.
                            local rebuilt = (id ~= nil) and Utils.ResolveNumber(id) or 0
                            if rebuilt > 0 then
                                key = rebuilt
                            else
                                local cname = sp.creatureName
                                if cname and not (issecretvalue and issecretvalue(cname)) then
                                    key = "name:" .. tostring(cname)
                                else
                                    -- Nothing keyable left. A unique key keeps
                                    -- the row visible; collapsing them all onto
                                    -- one key would silently drop spells.
                                    unkeyable = unkeyable + 1
                                    key = "secret:" .. unkeyable
                                end
                            end
                        end
                        if not merged[key] then
                            merged[key] = sp
                        end
                    end
                end
            end
            -- Build sortable list with resolved amount so taint doesn't
            -- bite the sort comparator.
            local sorted = {}
            for _, sp in pairs(merged) do
                sorted[#sorted + 1] = { sp = sp, amt = Utils.ResolveNumber(sp.totalAmount) }
            end
            table.sort(sorted, function(a, b) return a.amt > b.amt end)

            if #sorted > 0 then
                local cachedSpells = {}
                local spellTotal = 0
                local resolvedCasts1 = ResolveCastSpells(actor, self) or {}
                local _ttMax = (EDM.db and EDM.db.profile.tooltip and EDM.db.profile.tooltip.maxSpells) or 30
                local raw = sorted   -- shadow `raw` for the loop below
                for si = 1, math.min(_ttMax, #raw) do
                    local sp = raw[si].sp
                    -- C_Spell.GetSpellInfo directly, no issecretvalue on spellID
                    local spellName, spellIcon
                    local spellId = sp.spellID
                    if spellId and C_Spell and C_Spell.GetSpellInfo then
                        local spellInfo = C_Spell.GetSpellInfo(spellId)
                        if spellInfo then
                            spellName = spellInfo.name
                            spellIcon = spellInfo.iconID
                        end
                    end
                    if not spellName and sp.combatSpellDetails then
                        spellName = sp.combatSpellDetails.unitName
                        spellIcon = spellIcon or sp.combatSpellDetails.specIconID
                    end
                    if not spellName and sp.creatureName then
                        local cn = sp.creatureName
                        if not (issecretvalue and issecretvalue(cn)) then
                            spellName = cn
                        end
                    end
                    -- SecretValue-safe: Utils.ResolveNumber rebuilds via byte extraction.
                    local amt = Utils.ResolveNumber(sp.totalAmount)
                    local ps  = Utils.ResolveNumber(sp.amountPerSecond)
                    spellTotal = spellTotal + amt
                    -- Skip zero-amount utility entries (Heroic Leap etc.)
                    if amt > 0 then
                        cachedSpells[#cachedSpells + 1] = {
                            name = spellName or ("Spell " .. si),
                            icon = spellIcon or 136243,
                            amount = amt,
                            amountText = Utils.FormatNumber(amt),
                            dpsText = Utils.FormatNumber(ps),
                            castsText = CastCountText(resolvedCasts1, spellId),
                            spellID = spellId,
                            _unresolved = (spellName == nil),
                        }
                    end
                end
                if spellTotal > 0 then
                    for _, csp in ipairs(cachedSpells) do
                        csp.pctText = string.format("%.1f%%", (csp.amount / spellTotal) * 100)
                    end
                end
                bar._cachedSpells = cachedSpells
            end
        end
    end
end

function Instance:LayoutBars(forceLayout)
    local barHeight = (EDM.db and EDM.db.profile.bars.height) or 18
    local spacing = (EDM.db and EDM.db.profile.bars.spacing) or 1
    local growDirectionRaw = (EDM.db and EDM.db.profile.bars.growDirection) or "DOWN"
    local growDirection = string.lower(growDirectionRaw)
    local startIndex = math.floor(self.scrollOffset) + 1

    -- Skip expensive layout if nothing changed since last call
    if not forceLayout
       and self._lastBarCount == self.barCount
       and self._lastScrollStart == startIndex
       and self._lastBarHeight == barHeight
       and self._lastGrowDir == growDirection then
        return
    end
    self._lastBarCount = self.barCount
    self._lastScrollStart = startIndex
    self._lastBarHeight = barHeight
    self._lastGrowDir = growDirection

    local contentWidth = self.content:GetWidth() or 280
    local visibleCount = self:GetVisibleBarCount() + 1
    local growUp = (growDirection == "up")

    for i = 1, self.barCount do
        local bar = self.bars[i]
        if bar then
            if i >= startIndex and i < startIndex + visibleCount then
                local displayIndex = i - startIndex
                bar:ClearAllPoints()
                if growUp then
                    bar:SetPoint("BOTTOMLEFT", self.scrollChild, "BOTTOMLEFT", 0, displayIndex * (barHeight + spacing))
                else
                    bar:SetPoint("TOPLEFT", self.scrollChild, "TOPLEFT", 0, -displayIndex * (barHeight + spacing))
                end
                bar:SetSize(contentWidth, barHeight)
                bar:Show()
            else
                bar:Hide()
            end
        end
    end

    self.scrollChild:SetHeight(self.barCount * (barHeight + spacing))
end

--- UI Manager ---

function UI:Initialize()
    if self.initialized then return end

    -- Try to restore saved windows from character data
    local savedWindows = EDM.db and EDM.db.char and EDM.db.char.windows
    local windowsCreated = 0

    if savedWindows then
        -- Sort by ID to restore in order
        local sortedIds = {}
        for id in pairs(savedWindows) do
            table.insert(sortedIds, id)
        end
        table.sort(sortedIds)

        for _, id in ipairs(sortedIds) do
            local winData = savedWindows[id]
            if winData then
                -- Use the SAME ID as the saved data to avoid duplicates
                local instance = Instance:New(id, winData.mode or C.DISPLAY_MODE.DAMAGE_DONE)
                self.instances[id] = instance
                -- Keep instanceCounter at or above the highest ID
                if id > self.instanceCounter then
                    self.instanceCounter = id
                end
                windowsCreated = windowsCreated + 1
            end
        end
    end

    -- Create at least one window if none were restored
    if windowsCreated == 0 then
        self:CreateNewInstance(C.DISPLAY_MODE.DAMAGE_DONE)
    end

    -- Set mainFrame reference for visibility/show/hide from Core
    for _, inst in pairs(self.instances) do
        if inst and inst.frame then
            self.mainFrame = inst.frame
            break
        end
    end

    self.initialized = true

    -- Register crit flash CLEU listener (safe now that instance frames exist)
    self:RegisterCritFlash()

    -- Apply all profile settings (window size, fonts, colors, etc.)
    -- This ensures profile values override stale charSettings from SavePosition
    pcall(self.ApplySettings, self)

    -- Initialize optional bolt-on UI modules (safe if they aren't present)
    if EDM.UI.DeathRecap and EDM.UI.DeathRecap.Initialize then
        pcall(EDM.UI.DeathRecap.Initialize, EDM.UI.DeathRecap)
    end
    if EDM.UI.ArenaSummary and EDM.UI.ArenaSummary.Initialize then
        pcall(EDM.UI.ArenaSummary.Initialize, EDM.UI.ArenaSummary)
    end
    if EDM.UI.WindowGroup and EDM.UI.WindowGroup.Initialize then
        pcall(EDM.UI.WindowGroup.Initialize, EDM.UI.WindowGroup)
    end

    Utils.Debug("UI initialized with", windowsCreated > 0 and windowsCreated or 1, "window(s)")
end

-- Re-apply saved geometry to every open window.
--
-- Windows are built during OnEnable, and the diagnostic showed the stored
-- geometry being present later while the windows had been placed by default:
-- "1 per character, 1 in profile" alongside "0 from save, 1 placed by
-- default". So the read at build time saw nothing that the very same read
-- finds afterwards -- the database is not reliably ready that early on every
-- client. Rather than keep guessing at the ordering, the geometry is applied
-- again here, once, at a point where the database is certainly up.
--
-- Safe to call more than once: it only ever writes values that are stored,
-- and a window the user has already moved this session is left alone.
function UI:RestoreAllGeometry()
    if not (EDM.db and self.instances) then return 0 end
    local charWindows = EDM.db.char and EDM.db.char.windows
    local profWindows = EDM.db.profile and EDM.db.profile._windows
    if not (charWindows or profWindows) then return 0 end

    local restored = 0
    for id, inst in pairs(self.instances) do
        local saved = (charWindows and charWindows[id]) or (profWindows and profWindows[id])
        if id == 1 and EDM.UserConfig and EDM.UserConfig.window then
            saved = EDM.UserConfig.window
        end
        if saved and inst.frame and not inst._userPlaced then
            if saved.width and saved.height then
                inst.frame:SetSize(saved.width, saved.height)
            end
            if saved.scale then inst.frame:SetScale(saved.scale) end
            if saved.point then
                inst.frame:ClearAllPoints()
                inst.frame:SetPoint(saved.point, UIParent,
                    saved.relPoint or saved.point, saved.x or 0, saved.y or 0)
                inst._placedBy = "restore"
                restored = restored + 1
            end
        end
    end
    return restored
end

function UI:CreateNewInstance(mode)
    self.instanceCounter = self.instanceCounter + 1
    local instance = Instance:New(self.instanceCounter, mode)
    self.instances[self.instanceCounter] = instance
    -- Ensure mainFrame reference exists for visibility/show/hide
    if not self.mainFrame and instance.frame then
        self.mainFrame = instance.frame
    end
    return instance
end

function UI:DestroyInstance(id)
    local instance = self.instances[id]
    if instance then
        -- Break any window-group links pointing at this instance so we
        -- don't leave dangling snap ids behind.
        if EDM.UI.WindowGroup and EDM.UI.WindowGroup.BreakFromGroup then
            pcall(EDM.UI.WindowGroup.BreakFromGroup, EDM.UI.WindowGroup, instance)
        end

        -- Return bars to pool
        instance:ClearBars()
        -- Hide and destroy frame
        if instance.frame then
            instance.frame:Hide()
            instance.frame:SetParent(nil)
        end
        self.instances[id] = nil

        -- Remove from saved data so it doesn't get restored on reload
        if EDM.db and EDM.db.char and EDM.db.char.windows then
            EDM.db.char.windows[id] = nil
            -- Also strip any references to this id from other windows'
            -- persisted snap arrays so a reload won't re-link to a ghost.
            for otherId, data in pairs(EDM.db.char.windows) do
                if data and data.snap then
                    for i = #data.snap, 1, -1 do
                        if data.snap[i] == id then table.remove(data.snap, i) end
                    end
                end
            end
        end
    end
end

function UI:GetBarFromPool()
    -- Check pool for available bar
    for i, bar in ipairs(self.barPool) do
        if not bar.inUse then
            bar.inUse = true
            bar:Show()
            -- Apply current font settings (ensures font stays correct even if bar was created before settings changed)
            ApplyBarFont(bar)
            -- Slide-in animation: fade bar in from transparent
            local useFadeIn = EDM.db and EDM.db.profile.bars.fadeInBars ~= false
            if useFadeIn and bar._fadeInAG then
                bar:SetAlpha(0)
                bar._fadeInAG:Play()
            end
            return bar
        end
    end

    -- Create new bar
    local bar = self:CreateBar()
    bar.inUse = true
    -- Apply current font settings to newly created bar
    ApplyBarFont(bar)
    table.insert(self.barPool, bar)
    return bar
end

function UI:ReturnBarToPool(bar)
    bar.inUse = false
    bar:Hide()
    bar:ClearAllPoints()
    -- Clear dirty-check state so bar re-renders fully when reused
    bar._lastValue = nil
    bar._lastRank = nil
    bar._lastTopValue = nil
    bar._lastTotal = nil
    bar._lastPerSecond = nil
    bar._lastGuid = nil
    bar._lastPlainAmount = nil
    bar._lastCanFormat = nil
    bar._lastColorClass = nil
    bar._lastColorRank = nil
    bar._lastName = nil
    bar._lastClass = nil
    bar._lastSpecIcon = nil
    if bar._rankPulseAG and bar._rankPulseAG:IsPlaying() then bar._rankPulseAG:Stop() end
    if bar._rankAccent then bar._rankAccent:SetAlpha(1); bar._rankAccent:Hide() end
    bar.actorData = nil
end

function UI:CreateBar()
    local db = EDM.db and EDM.db.profile.bars or C.DEFAULT_SETTINGS.profile.bars

    local bar = CreateFrame("Button", nil, UIParent, "BackdropTemplate")
    bar:SetHeight(db.height or 18)
    bar:EnableMouse(true)
    bar:SetFrameLevel(20)
    bar:RegisterForClicks("AnyUp")

    -- Background with subtle gradient for depth
    bar.bg = bar:CreateTexture(nil, "BACKGROUND")
    bar.bg:SetAllPoints()
    bar.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(bar.bg, "VERTICAL", 0.04, 0.04, 0.05, 0.92, 0.02, 0.02, 0.03, 0.92)

    -- Status bar (percentage fill) — use saved bar texture or skin default
    bar.statusBar = CreateFrame("StatusBar", nil, bar)
    bar.statusBar:SetAllPoints()
    bar.statusBar:SetMinMaxValues(0, 1)
    bar.statusBar:SetValue(0)
    local barTextureName = db.texture or "EDM Modern"
    local barTexture = LSM:Fetch("statusbar", barTextureName) or "Interface\\TargetingFrame\\UI-StatusBar"
    bar.statusBar:SetStatusBarTexture(barTexture)
    bar.statusBar:SetAlpha(0.88)
    bar.statusBar:EnableMouse(false)

    -- v2.4.18: depth overlays on the status bar. Same technique as the
    -- DetailWindow ability bars — gloss on top (lit-from-above), shadow
    -- at bottom (depth). Must live on bar.statusBar (not bar) at OVERLAY
    -- layer, otherwise the colored fill would cover them.
    bar.gloss = bar.statusBar:CreateTexture(nil, "OVERLAY", nil, 1)
    bar.gloss:SetPoint("TOPLEFT", 0, 0)
    bar.gloss:SetPoint("TOPRIGHT", 0, 0)
    bar.gloss:SetHeight(math.floor((db.height or 18) * 0.50))
    bar.gloss:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(bar.gloss, "VERTICAL", 1, 1, 1, 0.18, 1, 1, 1, 0)

    bar.shadow = bar.statusBar:CreateTexture(nil, "OVERLAY", nil, 0)
    bar.shadow:SetPoint("BOTTOMLEFT", 0, 0)
    bar.shadow:SetPoint("BOTTOMRIGHT", 0, 0)
    bar.shadow:SetHeight(math.floor((db.height or 18) * 0.45))
    bar.shadow:SetTexture("Interface\\Buttons\\WHITE8X8")
    EDM_SG(bar.shadow, "VERTICAL", 0, 0, 0, 0, 0, 0, 0, 0.40)

    -- Text overlay frame — renders ABOVE the statusBar fill so text is always readable
    bar.textOverlay = CreateFrame("Frame", nil, bar)
    bar.textOverlay:SetAllPoints()
    bar.textOverlay:SetFrameLevel(bar.statusBar:GetFrameLevel() + 2)
    bar.textOverlay:EnableMouse(false)

    -- Icon with tiny inset (on textOverlay so it's above the fill)
    bar.icon = bar.textOverlay:CreateTexture(nil, "OVERLAY")
    bar.icon:SetSize(db.height - 2, db.height - 2)
    bar.icon:SetPoint("LEFT", 1, 0)
    bar.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    -- Rank number (refined styling)
    bar.rankText = bar.textOverlay:CreateFontString(nil, "OVERLAY")
    SafeSetFont(bar.rankText, LocaleFallbackFont(), 8, "OUTLINE")
    bar.rankText:SetPoint("LEFT", bar.icon, "RIGHT", 3, 0)
    bar.rankText:SetWidth(14)
    bar.rankText:SetJustifyH("CENTER")
    bar.rankText:SetTextColor(0.65, 0.65, 0.72, 0.9)
    bar.rankText:SetShadowOffset(1, -1)
    bar.rankText:SetShadowColor(0, 0, 0, 1)

    -- Name (slightly more padding)
    bar.nameText = bar.textOverlay:CreateFontString(nil, "OVERLAY")
    SafeSetFont(bar.nameText, LocaleFallbackFont(), 10, "OUTLINE")
    bar.nameText:SetPoint("LEFT", bar.rankText, "RIGHT", 3, 0)
    bar.nameText:SetJustifyH("LEFT")
    bar.nameText:SetWordWrap(false)
    bar.nameText:SetShadowOffset(1, -1)
    bar.nameText:SetShadowColor(0, 0, 0, 1)

    -- Value (right side). NO width cap and NO SetWordWrap(false) — those
    -- caps caused live arena values to render as truncated/empty.
    bar.valueText = bar.textOverlay:CreateFontString(nil, "OVERLAY")
    SafeSetFont(bar.valueText, LocaleFallbackFont(), 9, "OUTLINE")
    bar.valueText:SetPoint("RIGHT", bar, "RIGHT", -5, 0)
    bar.valueText:SetJustifyH("RIGHT")
    bar.valueText:SetShadowOffset(1, -1)
    bar.valueText:SetShadowColor(0, 0, 0, 1)

    -- Right-hand columns. Each is its own fixed-width, right-aligned string
    -- instead of one concatenated blob, which is the only way a header can
    -- label them and the only way they cannot run into each other. Order left
    -- to right: item level, Mythic+, total, rate, percent.
    bar.cols = {}
    for _, key in ipairs(UI.BAR_COLUMNS) do
        local fs = bar.textOverlay:CreateFontString(nil, "OVERLAY")
        SafeSetFont(fs, LocaleFallbackFont(), 9, "OUTLINE")
        fs:SetJustifyH("RIGHT")
        fs:SetWordWrap(false)
        fs:SetShadowOffset(1, -1)
        fs:SetShadowColor(0, 0, 0, 1)
        bar.cols[key] = fs
    end
    -- Anchor them right here. GetBar hands out pooled bars without running
    -- ApplySettings, and a FontString with no SetPoint renders nowhere: the
    -- old single value string was anchored at creation for exactly this
    -- reason, and the columns have to be too. ApplySettings re-lays them out
    -- afterwards with the configured font.
    bar._leftmostCol = UI:LayoutBarColumns(bar, nil, db.valueFontSize or ((db.fontSize or 11) - 1), nil)

    -- The name yields to the value dynamically instead of reserving a fixed
    -- 72px. That reserve was guesswork and too small: a full damage row like
    -- "350.3K  8.8K DPS  28.9%" needs far more, so the value grew left into
    -- the name. Anchoring to the value's left edge means the name always gets
    -- exactly the space that is actually left over — and gets the whole row
    -- when the value is hidden or empty.
    bar.nameText:SetPoint("RIGHT", bar._leftmostCol or bar.valueText, "LEFT", -6, 0)

    -- Highlight (subtle glow on hover using custom texture)
    bar.highlight = bar:CreateTexture(nil, "HIGHLIGHT")
    bar.highlight:SetAllPoints()
    local TEXTURE_PATH = "Interface\\AddOns\\EpicDamageMeter\\Textures\\"
    bar.highlight:SetTexture(TEXTURE_PATH .. "highlight_bar")
    bar.highlight:SetVertexColor(1, 1, 1, 0.25)

    -- Top-rank accent: a thin gold edge marking the #1 performer at a glance.
    -- Toggled per-render (SetBarData + the C_DamageMeter path); hidden by default.
    bar._rankAccent = bar.textOverlay:CreateTexture(nil, "OVERLAY", nil, 3)
    bar._rankAccent:SetTexture("Interface\\Buttons\\WHITE8X8")
    bar._rankAccent:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
    bar._rankAccent:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
    bar._rankAccent:SetWidth(3)
    EDM_SG(bar._rankAccent, "VERTICAL", 1.0, 0.92, 0.45, 1, 1.0, 0.78, 0.12, 1)
    bar._rankAccent:Hide()

    -- ── Spark/glow at bar leading edge () ──
    bar._spark = bar.statusBar:CreateTexture(nil, "OVERLAY")
    bar._spark:SetTexture(BTN_ICON_PATH .. "spark_custom")
    bar._spark:SetSize(12, bar:GetHeight() * 2.5)
    bar._spark:SetBlendMode("ADD")
    bar._spark:SetAlpha(0)
    bar._spark:SetPoint("CENTER", bar.statusBar:GetStatusBarTexture(), "RIGHT", 0, 0)

    -- ── Smooth animation support (per-skin easing + spark) ──
    bar._animTarget = 0
    bar._animCurrent = 0
    bar._animElapsed = 0
    bar._edmAnimStyle = "smooth"      -- set by Skins:ApplyBar
    bar._edmSparkIntensity = 0.6      -- set by Skins:ApplyBar
    bar.statusBar:SetScript("OnUpdate", function(self, elapsed)
        local barParent = self:GetParent()
        if not barParent._animating then
            -- Fade spark out when idle
            if barParent._spark and barParent._sparkAlpha and barParent._sparkAlpha > 0 then
                barParent._sparkAlpha = math.max(0, barParent._sparkAlpha - elapsed * 3)
                barParent._spark:SetAlpha(barParent._sparkAlpha)
            end
            return
        end
        local speed = barParent._animSpeed or 0.3
        local style = barParent._edmAnimStyle or "smooth"
        local diff = barParent._animTarget - barParent._animCurrent
        local t

        if style == "snappy" then
            -- Fast approach — reaches target quickly, feels crisp
            t = 1 - math.exp(-elapsed / speed * 12)
        elseif style == "elastic" then
            -- Overshoots slightly then settles — bouncy, magical
            barParent._animElapsed = barParent._animElapsed + elapsed
            local progress = math.min(1, barParent._animElapsed / speed)
            -- Elastic formula: overshoot at 70%, settle at 100%
            local s = 1 - math.exp(-progress * 5) * math.cos(progress * 3.14159 * 1.2)
            barParent._animCurrent = barParent._animCurrent + diff * math.min(1, math.max(0, s * elapsed / speed * 8))
            self:SetValue(barParent._animCurrent)
            -- Spark
            if barParent._spark then
                local showSpark = EDM.db and EDM.db.profile.bars.showSpark ~= false
                if showSpark then
                    local delta = math.abs(diff)
                    local intensity = barParent._edmSparkIntensity or 0.6
                    barParent._sparkAlpha = math.min(intensity, delta * 4)
                    barParent._spark:SetAlpha(barParent._sparkAlpha)
                else
                    barParent._spark:SetAlpha(0)
                end
            end
            if math.abs(diff) < 0.001 then
                barParent._animCurrent = barParent._animTarget
                self:SetValue(barParent._animTarget)
                barParent._animating = false
                barParent._animElapsed = 0
            end
            return
        else
            -- "smooth" — buttery exponential lerp (default)
            t = 1 - math.exp(-elapsed / speed * 6)
        end

        barParent._animCurrent = barParent._animCurrent + diff * t
        self:SetValue(barParent._animCurrent)

        -- Show spark while bar is moving (if enabled)
        if barParent._spark then
            local showSpark = EDM.db and EDM.db.profile.bars.showSpark ~= false
            if showSpark then
                local delta = math.abs(barParent._animTarget - barParent._animCurrent)
                local intensity = barParent._edmSparkIntensity or 0.6
                barParent._sparkAlpha = math.min(intensity, delta * 4)
                barParent._spark:SetAlpha(barParent._sparkAlpha)
            else
                barParent._spark:SetAlpha(0)
            end
        end

        if math.abs(barParent._animTarget - barParent._animCurrent) < 0.001 then
            barParent._animCurrent = barParent._animTarget
            self:SetValue(barParent._animTarget)
            barParent._animating = false
            barParent._animElapsed = 0
        end
    end)

    -- ── Flash on crit overlay ──
    bar._flashOverlay = bar:CreateTexture(nil, "OVERLAY")
    bar._flashOverlay:SetAllPoints()
    bar._flashOverlay:SetColorTexture(1, 1, 1, 0)
    bar._flashOverlay:Hide()
    bar._flashAG = bar._flashOverlay:CreateAnimationGroup()
    local fadeIn = bar._flashAG:CreateAnimation("Alpha")
    fadeIn:SetFromAlpha(0)
    fadeIn:SetToAlpha(0.45)
    fadeIn:SetDuration(0.06)
    fadeIn:SetOrder(1)
    local fadeOut = bar._flashAG:CreateAnimation("Alpha")
    fadeOut:SetFromAlpha(0.45)
    fadeOut:SetToAlpha(0)
    fadeOut:SetDuration(0.30)
    fadeOut:SetOrder(2)
    bar._flashAG:SetScript("OnPlay", function() bar._flashOverlay:Show(); bar._flashOverlay:SetAlpha(0) end)
    bar._flashAG:SetScript("OnFinished", function() bar._flashOverlay:Hide(); bar._flashOverlay:SetAlpha(0) end)

    -- ── Slide/fade-in animation for new bars ──
    bar._fadeInAG = bar:CreateAnimationGroup()
    local slideIn = bar._fadeInAG:CreateAnimation("Alpha")
    slideIn:SetFromAlpha(0)
    slideIn:SetToAlpha(1)
    slideIn:SetDuration(0.25)
    slideIn:SetSmoothing("OUT")
    bar._fadeInAG:SetScript("OnFinished", function() bar:SetAlpha(1) end)

    -- Click handlers
    bar:SetScript("OnClick", function(self, button)
        if button == "LeftButton" then
            if not self.actorData then return end
            -- Shift+Click: legacy stat window (pills + tabs). Plain click:
            -- full breakdown browser (players / segments / spells / targets).
            if IsShiftKeyDown() or not EDM.BreakdownBrowser then
                if EDM.DetailWindow then
                    -- Pass plain GUID for C_DamageMeter spell queries (SecretValue GUIDs are rejected by API)
                    EDM.DetailWindow:Show(self.actorData, self.instance, self.plainGUID)
                end
            else
                EDM.BreakdownBrowser:Open(self.actorData, self.instance)
            end
        elseif button == "RightButton" then
            if self.instance then
                self.instance:ShowModeMenu()
            end
        end
    end)

    bar:SetScript("OnEnter", function(self)
        local hStyle = self._edmHoverStyle or "glow"
        if self._edmGlowOnHover and self.statusBar then
            local tex = self.statusBar:GetStatusBarTexture()
            if tex and tex.SetBlendMode then
                if hStyle == "glow" or hStyle == "neonPulse" or hStyle == "arcane" or hStyle == "ember" or hStyle == "frost" or hStyle == "holoPulse" then
                    tex:SetBlendMode("ADD")
                elseif hStyle == "brighten" then
                    tex:SetBlendMode("ADD")
                elseif hStyle == "subtle" then
                    -- Do nothing — minimal hover
                elseif hStyle == "borderFlash" then
                    -- Flash border accents brighter
                    if self._edmAccentTop then self._edmAccentTop:SetAlpha(math.min(1, (self._edmAccentTop:GetAlpha() or 0) + 0.4)) end
                    if self._edmAccentBot then self._edmAccentBot:SetAlpha(math.min(1, (self._edmAccentBot:GetAlpha() or 0) + 0.4)) end
                else
                    tex:SetBlendMode("ADD")
                end
            end
        end
        if self.actorData then
            -- The rich tooltip must never be able to leave you with nothing.
            -- It has died on secret values more than once, and because this
            -- call was unguarded the result was no tooltip at all -- which in
            -- combat is exactly when the explanation is needed. Any failure
            -- now falls back to name plus the combat notice, and is recorded
            -- so it can still be found in /edm diag.
            local ok, err = pcall(UI.ShowBarTooltip, UI, self, self.actorData, self.instance)
            if not ok then
                if Utils and Utils.LogError then
                    Utils.LogError("TOOLTIP", "ShowBarTooltip: " .. tostring(err))
                end
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                local n = self.nameText and self.nameText:GetText()
                if n then GameTooltip:AddLine(n) end
                if EDM.useMeterAPI and InCombatLockdown() then
                    GameTooltip:AddLine(L("Limited during combat (Blizzard API)")
                        or "Limited during combat (Blizzard API)", 0.9, 0.6, 0.2)
                end
                GameTooltip:Show()
            end
        end
    end)

    bar:SetScript("OnLeave", function(self)
        -- Reset blend mode on the statusbar texture
        if self._edmGlowOnHover and self.statusBar then
            local tex = self.statusBar:GetStatusBarTexture()
            if tex and tex.SetBlendMode then tex:SetBlendMode("BLEND") end
        end
        -- Reset borderFlash hover style
        local hStyle = self._edmHoverStyle
        if hStyle == "borderFlash" then
            if self._edmAccentTop then self._edmAccentTop:SetAlpha(math.max(0, (self._edmAccentTop:GetAlpha() or 0) - 0.4)) end
            if self._edmAccentBot then self._edmAccentBot:SetAlpha(math.max(0, (self._edmAccentBot:GetAlpha() or 0) - 0.4)) end
        end
        UI:HideBarTooltip()
    end)

    return bar
end

-- Spell tooltip (icons, colored bars, amounts, DPS, %)
do
    local TT = {}  -- tooltip namespace
    TT.MAX_ROWS = 30  -- rows are created on demand up to this limit
    -- Target rows. Was a hard 3, which silently dropped everything past the
    -- third target: in a 3v3 you fight three players plus pets, so two of them
    -- were simply absent from the list with nothing indicating it. Raids and
    -- dungeons hit the same ceiling.
    TT.MAX_TARGET_ROWS = 10
    TT.ROW_HEIGHT = 20
    TT.ICON_SIZE = 18
    TT.WIDTH = 420   -- names get room beside the numbers block; 360 clipped "Meister der Treff..."
    TT.HEADER_HEIGHT = 52  -- space for header + column labels
    -- Room for the actor name and the line under it. TT:Show receives
    -- headerText and subHeaderText from every call site; without this
    -- block they are simply discarded and the tooltip opens straight into
    -- the column labels, with no name and no combat notice.
    TT.TITLE_H = 32

    function TT:Create()
        if self.frame then return end

        local f = CreateFrame("Frame", "EDMSpellTooltip", UIParent, "BackdropTemplate")
        f:SetFrameStrata("TOOLTIP")
        f:SetFrameLevel(200)
        f:SetSize(self.WIDTH, 50)
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        f:SetBackdropColor(0.04, 0.04, 0.06, 0.97)
        f:SetBackdropBorderColor(0.22, 0.28, 0.40, 0.8)
        f:EnableMouse(false)
        f:SetClampedToScreen(true)
        f:Hide()

        -- Top accent line (gradient glow)
        f.topLine = f:CreateTexture(nil, "OVERLAY", nil, 2)
        f.topLine:SetHeight(1)
        f.topLine:SetPoint("TOPLEFT", 1, -1)
        f.topLine:SetPoint("TOPRIGHT", -1, -1)
        f.topLine:SetTexture("Interface\\Buttons\\WHITE8X8")
        EDM_SG(f.topLine, "HORIZONTAL", 0.30, 0.55, 1.0, 0.6, 0.55, 0.35, 1.0, 0.25)

        -- Column header row
        f.header = f:CreateFontString(nil, "OVERLAY")
        SafeSetFont(f.header, LocaleFallbackFont(), 12, "OUTLINE")
        f.header:SetPoint("TOPLEFT", 8, -6)
        f.header:SetPoint("TOPRIGHT", -8, -6)
        f.header:SetJustifyH("LEFT")

        f.subHeader = f:CreateFontString(nil, "OVERLAY")
        SafeSetFont(f.subHeader, LocaleFallbackFont(), 10, "")
        f.subHeader:SetPoint("TOPLEFT", 8, -22)
        f.subHeader:SetPoint("TOPRIGHT", -8, -22)
        f.subHeader:SetJustifyH("LEFT")
        f.subHeader:SetTextColor(0.62, 0.66, 0.74, 1)

        local colY = -6 - self.TITLE_H
        local HEADER_COLOR = {0.55, 0.62, 0.75, 1}
        f.colName = f:CreateFontString(nil, "OVERLAY")
        SafeSetFont(f.colName, LocaleFallbackFont(), 9, "OUTLINE")
        f.colName:SetPoint("TOPLEFT", 24, colY)
        f.colName:SetTextColor(unpack(HEADER_COLOR))
        f.colName:SetText(L("Spell") or "Spell")

        f.colAmount = f:CreateFontString(nil, "OVERLAY")
        SafeSetFont(f.colAmount, LocaleFallbackFont(), 9, "OUTLINE")
        f.colAmount:SetPoint("TOPRIGHT", -102, colY)
        f.colAmount:SetJustifyH("RIGHT")
        f.colAmount:SetTextColor(unpack(HEADER_COLOR))
        f.colAmount:SetText(L("Total") or "Total")

        f.colDPS = f:CreateFontString(nil, "OVERLAY")
        SafeSetFont(f.colDPS, LocaleFallbackFont(), 9, "OUTLINE")
        f.colDPS:SetPoint("TOPRIGHT", -52, colY)
        f.colDPS:SetJustifyH("RIGHT")
        f.colDPS:SetTextColor(unpack(HEADER_COLOR))
        f.colDPS:SetText("DPS")

        f.colPct = f:CreateFontString(nil, "OVERLAY")
        SafeSetFont(f.colPct, LocaleFallbackFont(), 9, "OUTLINE")
        f.colPct:SetPoint("TOPRIGHT", -4, colY)
        f.colPct:SetJustifyH("RIGHT")
        f.colPct:SetTextColor(unpack(HEADER_COLOR))
        f.colPct:SetText("%")

        -- Separator below column headers (custom texture with fade effect)
        f.sep = f:CreateTexture(nil, "ARTWORK")
        f.sep:SetHeight(2)
        f.sep:SetPoint("TOPLEFT", 4, -18)
        f.sep:SetPoint("TOPRIGHT", -4, -18)
        local TEX_PATH = "Interface\\AddOns\\EpicDamageMeter\\Textures\\"
        f.sep:SetTexture(TEX_PATH .. "separator")

        -- Spell rows
        f.rows = {}
        local rowStart = -20 - self.TITLE_H
        for i = 1, self.MAX_ROWS do
            local row = CreateFrame("Frame", nil, f)
            row:SetHeight(self.ROW_HEIGHT)
            row:SetPoint("TOPLEFT", 4, rowStart - (i - 1) * self.ROW_HEIGHT)
            row:SetPoint("RIGHT", f, "RIGHT", -4, 0)

            -- Status bar fill (custom texture)
            row.bar = row:CreateTexture(nil, "BACKGROUND")
            row.bar:SetPoint("TOPLEFT", self.ICON_SIZE + 2, -1)
            row.bar:SetPoint("BOTTOMLEFT", self.ICON_SIZE + 2, 1)
            row.bar:SetHeight(self.ROW_HEIGHT - 2)
            local barTex = LSM:Fetch("statusbar", "EDM Modern") or "Interface\\TargetingFrame\\UI-StatusBar"
            row.bar:SetTexture(barTex)

            -- Dark bg behind bar
            row.bg = row:CreateTexture(nil, "BACKGROUND", nil, -1)
            row.bg:SetPoint("TOPLEFT", self.ICON_SIZE + 2, -1)
            row.bg:SetPoint("BOTTOMRIGHT", 0, 1)
            row.bg:SetColorTexture(0.06, 0.06, 0.08, 0.8)

            -- Icon
            row.icon = row:CreateTexture(nil, "ARTWORK")
            row.icon:SetSize(self.ICON_SIZE, self.ICON_SIZE)
            row.icon:SetPoint("LEFT", 0, 0)
            row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

            -- Spell name
            row.name = row:CreateFontString(nil, "OVERLAY")
            SafeSetFont(row.name, LocaleFallbackFont(), 9, "OUTLINE")
            row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
            row.name:SetPoint("RIGHT", row, "RIGHT", -154, 0)
            row.name:SetJustifyH("LEFT")
            row.name:SetWordWrap(false)
            row.name:SetTextColor(0.95, 0.95, 0.97, 1)
            row.name:SetShadowOffset(1, -1)
            row.name:SetShadowColor(0, 0, 0, 0.8)

            -- Amount text
            row.amount = row:CreateFontString(nil, "OVERLAY")
            SafeSetFont(row.amount, LocaleFallbackFont(), 9, "OUTLINE")
            row.amount:SetPoint("RIGHT", row, "RIGHT", -102, 0)
            row.amount:SetWidth(46)
            row.amount:SetJustifyH("RIGHT")
            row.amount:SetTextColor(0.95, 0.95, 0.95, 1)

            -- DPS text
            row.dps = row:CreateFontString(nil, "OVERLAY")
            SafeSetFont(row.dps, LocaleFallbackFont(), 9, "OUTLINE")
            row.dps:SetPoint("RIGHT", row, "RIGHT", -52, 0)
            row.dps:SetWidth(46)
            row.dps:SetJustifyH("RIGHT")
            row.dps:SetTextColor(0.70, 0.72, 0.78, 1)

            -- Percent text
            row.pct = row:CreateFontString(nil, "OVERLAY")
            SafeSetFont(row.pct, LocaleFallbackFont(), 9, "OUTLINE")
            row.pct:SetPoint("RIGHT", row, "RIGHT", -2, 0)
            row.pct:SetJustifyH("RIGHT")
            row.pct:SetWidth(46)
            row.pct:SetTextColor(0.80, 0.80, 0.55, 1)

            row:Hide()
            f.rows[i] = row
        end

        self.frame = f
    end

    function TT:CreateRow(f, idx, font, fontSize, textColor, valueColor, showIcons)
        font = font or LocaleFallbackFont()
        fontSize = fontSize or 9
        textColor = textColor or {r=0.90, g=0.90, b=0.90, a=1}
        valueColor = valueColor or {r=0.70, g=0.80, b=1.0, a=1}
        local rowStart = -20 - self.TITLE_H

        local row = CreateFrame("Frame", nil, f)
        row:SetHeight(self.ROW_HEIGHT)
        row:SetPoint("TOPLEFT", 4, rowStart - (idx - 1) * self.ROW_HEIGHT)
        row:SetPoint("RIGHT", f, "RIGHT", -4, 0)

        row.bar = row:CreateTexture(nil, "BACKGROUND")
        row.bar:SetPoint("TOPLEFT", self.ICON_SIZE + 2, -1)
        row.bar:SetPoint("BOTTOMLEFT", self.ICON_SIZE + 2, 1)
        row.bar:SetHeight(self.ROW_HEIGHT - 2)
        local barTex = LSM:Fetch("statusbar", "EDM Modern") or "Interface\\TargetingFrame\\UI-StatusBar"
        row.bar:SetTexture(barTex)

        row.bg = row:CreateTexture(nil, "BACKGROUND", nil, -1)
        row.bg:SetPoint("TOPLEFT", self.ICON_SIZE + 2, -1)
        row.bg:SetPoint("BOTTOMRIGHT", 0, 1)
        row.bg:SetColorTexture(0.06, 0.06, 0.08, 0.8)

        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(self.ICON_SIZE, self.ICON_SIZE)
        row.icon:SetPoint("LEFT", 0, 0)
        row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        row.icon:SetShown(showIcons ~= false)

        row.name = row:CreateFontString(nil, "OVERLAY")
        SafeSetFont(row.name, font, fontSize, "OUTLINE")
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
        row.name:SetPoint("RIGHT", row, "RIGHT", -154, 0)
        row.name:SetJustifyH("LEFT"); row.name:SetWordWrap(false)
        row.name:SetTextColor(textColor.r, textColor.g, textColor.b, textColor.a or 1)
        row.name:SetShadowOffset(1, -1); row.name:SetShadowColor(0, 0, 0, 0.8)

        row.amount = row:CreateFontString(nil, "OVERLAY")
        SafeSetFont(row.amount, font, fontSize, "OUTLINE")
        row.amount:SetPoint("RIGHT", row, "RIGHT", -102, 0)
        row.amount:SetWidth(46); row.amount:SetJustifyH("RIGHT")
        row.amount:SetTextColor(valueColor.r, valueColor.g, valueColor.b, valueColor.a or 1)

        row.dps = row:CreateFontString(nil, "OVERLAY")
        SafeSetFont(row.dps, font, fontSize, "OUTLINE")
        row.dps:SetPoint("RIGHT", row, "RIGHT", -52, 0)
        row.dps:SetWidth(46); row.dps:SetJustifyH("RIGHT")
        row.dps:SetTextColor(valueColor.r, valueColor.g, valueColor.b, valueColor.a or 1)

        row.pct = row:CreateFontString(nil, "OVERLAY")
        SafeSetFont(row.pct, font, fontSize, "OUTLINE")
        row.pct:SetPoint("RIGHT", row, "RIGHT", -2, 0)
        row.pct:SetJustifyH("RIGHT"); row.pct:SetWidth(46)
        row.pct:SetTextColor(valueColor.r * 0.85, valueColor.g * 0.85, valueColor.b * 0.85, 0.9)

        row:Hide()
        f.rows[idx] = row
        return row
    end

    function TT:Hide()
        if self.frame then self.frame:Hide() end
    end

    -- spells: array of {name, icon, amount(number), amountText, dpsText, pctText}
    -- Lazily build the "Targets" section: a header strip plus up to 3 rows
    -- mirroring the spell-row layout (icon, name, amount, dps, pct, fill bar).
    function TT:EnsureTargetRows(f)
        if f.tHeader then return end

        local h = CreateFrame("Frame", nil, f)
        h:SetHeight(18)
        h.line = h:CreateTexture(nil, "ARTWORK")
        h.line:SetHeight(1)
        h.line:SetPoint("TOPLEFT", 0, 0)
        h.line:SetPoint("TOPRIGHT", 0, 0)
        h.line:SetTexture("Interface\\Buttons\\WHITE8X8")
        EDM_SG(h.line, "HORIZONTAL", 0.85, 0.65, 0.25, 0.6, 0.4, 0.3, 0.1, 0.15)
        h.label = h:CreateFontString(nil, "OVERLAY")
        SafeSetFont(h.label, LocaleFallbackFont(), 9, "OUTLINE")
        h.label:SetPoint("LEFT", 4, -1)
        h.label:SetTextColor(0.95, 0.75, 0.30, 1)
        f.tHeader = h

        f.trows = {}
        for j = 1, self.MAX_TARGET_ROWS do
            local row = CreateFrame("Frame", nil, f)
            row:SetHeight(self.ROW_HEIGHT)

            row.bar = row:CreateTexture(nil, "BACKGROUND")
            row.bar:SetPoint("TOPLEFT", self.ICON_SIZE + 2, -1)
            row.bar:SetPoint("BOTTOMLEFT", self.ICON_SIZE + 2, 1)
            row.bar:SetHeight(self.ROW_HEIGHT - 2)
            local barTex = LSM:Fetch("statusbar", "EDM Modern") or "Interface\\TargetingFrame\\UI-StatusBar"
            row.bar:SetTexture(barTex)

            row.bg = row:CreateTexture(nil, "BACKGROUND", nil, -1)
            row.bg:SetPoint("TOPLEFT", self.ICON_SIZE + 2, -1)
            row.bg:SetPoint("BOTTOMRIGHT", 0, 1)
            row.bg:SetColorTexture(0.06, 0.06, 0.08, 0.8)

            row.icon = row:CreateTexture(nil, "ARTWORK")
            row.icon:SetSize(self.ICON_SIZE, self.ICON_SIZE)
            row.icon:SetPoint("LEFT", 0, 0)
            row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

            row.name = row:CreateFontString(nil, "OVERLAY")
            SafeSetFont(row.name, LocaleFallbackFont(), 9, "OUTLINE")
            row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
            row.name:SetPoint("RIGHT", row, "RIGHT", -154, 0)
            row.name:SetJustifyH("LEFT"); row.name:SetWordWrap(false)
            row.name:SetShadowOffset(1, -1); row.name:SetShadowColor(0, 0, 0, 0.8)

            row.amount = row:CreateFontString(nil, "OVERLAY")
            SafeSetFont(row.amount, LocaleFallbackFont(), 9, "OUTLINE")
            row.amount:SetPoint("RIGHT", row, "RIGHT", -102, 0)
            row.amount:SetWidth(46); row.amount:SetJustifyH("RIGHT")

            row.dps = row:CreateFontString(nil, "OVERLAY")
            SafeSetFont(row.dps, LocaleFallbackFont(), 9, "OUTLINE")
            row.dps:SetPoint("RIGHT", row, "RIGHT", -52, 0)
            row.dps:SetWidth(46); row.dps:SetJustifyH("RIGHT")

            row.pct = row:CreateFontString(nil, "OVERLAY")
            SafeSetFont(row.pct, LocaleFallbackFont(), 9, "OUTLINE")
            row.pct:SetPoint("RIGHT", row, "RIGHT", -2, 0)
            row.pct:SetWidth(46); row.pct:SetJustifyH("RIGHT")

            row:Hide()
            f.trows[j] = row
        end
    end

    function TT:Show(anchor, headerText, subHeaderText, spells, barColor, isHeal, targets, targetsTitle)
        self:Create()
        local f = self.frame

        -- Apply tooltip settings from profile
        local ttdb = EDM.db and EDM.db.profile.tooltip or {}
        local ttFont = LSM:Fetch("font", ttdb.font or C.DEFAULT_FONT_NAME) or LocaleFallbackFont()
        local ttFontSize = ttdb.fontSize or 10
        local ttHeaderSize = ttdb.headerFontSize or 12
        local ttBgColor = ttdb.backgroundColor or {r=0.04, g=0.04, b=0.06, a=0.97}
        local ttBorderColor = ttdb.borderColor or {r=0.22, g=0.28, b=0.40, a=0.8}
        local ttHeaderColor = ttdb.headerColor or {r=1.0, g=0.82, b=0.0, a=1}
        local ttTextColor = ttdb.textColor or {r=0.90, g=0.90, b=0.90, a=1}
        local ttValueColor = ttdb.valueColor or {r=0.70, g=0.80, b=1.0, a=1}
        local showSpellIcons = ttdb.showSpellIcons ~= false
        -- Show the full spell list. Legacy profiles carried very low caps
        -- (e.g. 6) which cut the breakdown short — treat those as "all".
        local maxSpells = ttdb.maxSpells or 30
        if maxSpells < 15 then maxSpells = 30 end

        -- Apply colors
        f:SetBackdropColor(Utils.RGBA(ttBgColor, 0.04, 0.04, 0.06, 0.97))
        f:SetBackdropBorderColor(Utils.RGBA(ttBorderColor, 0.22, 0.28, 0.40, 0.8))
        f.topLine:SetColorTexture(ttHeaderColor.r, ttHeaderColor.g, ttHeaderColor.b, 0.5)

        -- Apply fonts to column headers (uses top-level SafeSetFont with GetFont verify)
        SafeSetFont(f.colName, ttFont, ttFontSize - 1, "OUTLINE")
        SafeSetFont(f.colAmount, ttFont, ttFontSize - 1, "OUTLINE")
        SafeSetFont(f.colDPS, ttFont, ttFontSize - 1, "OUTLINE")
        SafeSetFont(f.colPct, ttFont, ttFontSize - 1, "OUTLINE")
        local hdrC = {ttHeaderColor.r * 0.7, ttHeaderColor.g * 0.7, ttHeaderColor.b * 0.7, 1}
        f.colName:SetTextColor(unpack(hdrC))
        f.colAmount:SetTextColor(unpack(hdrC))
        f.colDPS:SetTextColor(unpack(hdrC))
        f.colPct:SetTextColor(unpack(hdrC))

        -- Apply fonts and colors to each row
        for i = 1, self.MAX_ROWS do
            local row = f.rows[i]
            if row then
                SafeSetFont(row.name, ttFont, ttFontSize, "OUTLINE")
                SafeSetFont(row.amount, ttFont, ttFontSize, "OUTLINE")
                SafeSetFont(row.dps, ttFont, ttFontSize, "OUTLINE")
                SafeSetFont(row.pct, ttFont, ttFontSize, "OUTLINE")
                row.name:SetTextColor(ttTextColor.r, ttTextColor.g, ttTextColor.b, ttTextColor.a or 1)
                row.amount:SetTextColor(ttValueColor.r, ttValueColor.g, ttValueColor.b, ttValueColor.a or 1)
                row.dps:SetTextColor(ttValueColor.r, ttValueColor.g, ttValueColor.b, ttValueColor.a or 1)
                row.pct:SetTextColor(ttValueColor.r * 0.85, ttValueColor.g * 0.85, ttValueColor.b * 0.85, 0.9)
                if row.icon then
                    row.icon:SetShown(showSpellIcons)
                end
            end
        end

        -- Header. Every call site passes these; discarding them is what left
        -- the tooltip without a name and without the combat notice.
        SafeSetFont(f.header, ttFont, ttHeaderSize, "OUTLINE")
        f.header:SetText(headerText or "")
        -- Full row size with an outline. This line is a warning that the
        -- numbers below it are incomplete, so it has to survive being read
        -- at a glance over a bright background; a dim caption did not.
        SafeSetFont(f.subHeader, ttFont, ttFontSize, "OUTLINE")
        f.subHeader:SetText(subHeaderText or "")
        -- Explicit: this pair has been reported missing repeatedly, and a
        -- FontString left hidden by anything else in the frame would look
        -- exactly like the text never being set.
        f.header:Show()
        f.subHeader:SetShown((subHeaderText or "") ~= "")

        -- Update column header for heal vs damage
        f.colDPS:SetText(isHeal and "HPS" or "DPS")

        local count = math.min(#spells, maxSpells)
        local maxAmt = (count > 0 and spells[1].amount) or 1
        if maxAmt <= 0 then maxAmt = 1 end

        -- Create extra rows on demand if count exceeds pre-created rows
        while count > #f.rows do
            self:CreateRow(f, #f.rows + 1, ttFont, ttFontSize, ttTextColor, ttValueColor, showSpellIcons)
        end

        for i = 1, math.max(count, #f.rows) do
            local row = f.rows[i]
            if row and i <= count then
                local sp = spells[i]
                row.icon:SetTexture(sp.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                row.name:SetText(sp.name or "Unknown")
                row.amount:SetText(sp.amountText or "")
                row.dps:SetText(sp.dpsText or "")
                row.pct:SetText(sp.pctText or "")

                -- Bar fill proportional to top spell
                local fill = (sp.amount or 0) / maxAmt
                local barWidth = math.max(1, (self.WIDTH - self.ICON_SIZE - 12) * fill)
                row.bar:SetWidth(barWidth)
                row.bar:SetVertexColor(barColor[1] or 0.5, barColor[2] or 0.5, barColor[3] or 0.5, barColor[4] or 0.6)

                row:Show()
            elseif row then
                row:Hide()
            end
        end

        -- Targets section: top targets of this actor, rendered below the
        -- spell list with its own header strip.
        local tcount = 0
        if targets and #targets > 0 then
            self:EnsureTargetRows(f)
            tcount = math.min(self.MAX_TARGET_ROWS, #targets)
            local rowStart = -20 - self.TITLE_H
            local tY = rowStart - count * self.ROW_HEIGHT - 4

            f.tHeader:ClearAllPoints()
            f.tHeader:SetPoint("TOPLEFT", 4, tY)
            f.tHeader:SetPoint("TOPRIGHT", -4, tY)
            SafeSetFont(f.tHeader.label, ttFont, ttFontSize - 1, "OUTLINE")
            f.tHeader.label:SetText(targetsTitle or L("Targets") or "Targets")
            f.tHeader:Show()

            local tMax = (targets[1].amount and targets[1].amount > 0) and targets[1].amount or 1
            for j = 1, self.MAX_TARGET_ROWS do
                local row = f.trows[j]
                if j <= tcount then
                    local t = targets[j]
                    row:ClearAllPoints()
                    local ry = tY - 18 - (j - 1) * self.ROW_HEIGHT
                    row:SetPoint("TOPLEFT", 4, ry)
                    row:SetPoint("RIGHT", f, "RIGHT", -4, 0)
                    SafeSetFont(row.name, ttFont, ttFontSize, "OUTLINE")
                    SafeSetFont(row.amount, ttFont, ttFontSize, "OUTLINE")
                    SafeSetFont(row.dps, ttFont, ttFontSize, "OUTLINE")
                    SafeSetFont(row.pct, ttFont, ttFontSize, "OUTLINE")
                    row.name:SetTextColor(ttTextColor.r, ttTextColor.g, ttTextColor.b, ttTextColor.a or 1)
                    row.amount:SetTextColor(ttValueColor.r, ttValueColor.g, ttValueColor.b, ttValueColor.a or 1)
                    row.dps:SetTextColor(ttValueColor.r, ttValueColor.g, ttValueColor.b, ttValueColor.a or 1)
                    row.pct:SetTextColor(ttValueColor.r * 0.85, ttValueColor.g * 0.85, ttValueColor.b * 0.85, 0.9)
                    row.icon:SetTexture(t.icon or "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01")
                    row.icon:SetShown(showSpellIcons)
                    row.name:SetText(t.name or "?")
                    row.amount:SetText(t.amountText or "")
                    row.dps:SetText(t.dpsText or "")
                    row.pct:SetText(t.pctText or "")
                    local fill = (t.amount or 0) / tMax
                    row.bar:SetWidth(math.max(1, (self.WIDTH - self.ICON_SIZE - 12) * fill))
                    row.bar:SetVertexColor(0.85, 0.55, 0.20, 0.5)
                    row:Show()
                else
                    row:Hide()
                end
            end
        elseif f.tHeader then
            f.tHeader:Hide()
            for j = 1, self.MAX_TARGET_ROWS do f.trows[j]:Hide() end
        end

        local totalHeight = 24 + self.TITLE_H + count * self.ROW_HEIGHT + 4
        if tcount > 0 then
            totalHeight = totalHeight + 18 + tcount * self.ROW_HEIGHT + 2
        end
        f:SetHeight(totalHeight)

        -- Position beside the bar, flipping to whichever side has room. The
        -- frame is SetClampedToScreen, so if we always anchored to the right and
        -- the meter sat near the right screen edge, the clamp would shove the
        -- tooltip back LEFT — on top of the bars/names (the reported bug). By
        -- choosing the side with space we keep it beside the window, never over
        -- it, so the user can sweep down the list bar by bar.
        f:ClearAllPoints()
        local rightPx  = (anchor:GetRight() or 0) * (anchor:GetEffectiveScale() or 1)
        local screenPx = GetScreenWidth() * (UIParent:GetEffectiveScale() or 1)
        local ttPx     = (self.WIDTH + 8) * (f:GetEffectiveScale() or 1)
        if (rightPx + ttPx) <= screenPx then
            f:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 4, 4)
        else
            f:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -4, 4)
        end
        f:Show()
    end

    UI.SpellTooltip = TT
end

-- Resolve castSpells for an actor — returns the table directly if present,
-- otherwise looks up the DB actor by GUID (needed for C_DamageMeter bars on Retail
-- which have minimal actorData without CLEU fields).
ResolveCastSpells = function(actor, instance)
    if actor.castSpells and next(actor.castSpells) then return actor.castSpells end
    local guid = actor.guid
    if not guid or (issecretvalue and issecretvalue(guid)) then return nil end
    local segment
    if instance.segmentIndex == -1 then
        segment = DB.Data.overallSegment
    elseif instance.segmentIndex and instance.segmentIndex > 0 then
        segment = DB.Data.segments and DB.Data.segments[instance.segmentIndex]
    else
        segment = DB.Data.currentSegment
    end
    if segment and segment.actors and segment.actors[guid] then
        return segment.actors[guid].castSpells
    end
    return nil
end

-- Build the tooltip's target/source list for an actor: top 3 entries from
-- actor[field] (targets or sources) summed over `key` (damage/healing), with
-- segment-actor fallback for stub bars. Returns nil when there's no data.
local function BuildTargetList(actor, instance, field, key)
    local src = actor and actor[field]
    if (not src or not next(src)) and actor and actor.guid
       and not (issecretvalue and issecretvalue(actor.guid)) then
        local seg
        if instance.segmentIndex == -1 then seg = DB.Data.overallSegment
        elseif instance.segmentIndex and instance.segmentIndex > 0 then seg = DB.Data.segments and DB.Data.segments[instance.segmentIndex]
        else seg = DB.Data.currentSegment end
        local sa = seg and seg.actors and seg.actors[actor.guid]
        src = sa and sa[field]
    end

    -- Where the combat log cannot be read, damage targets come from inverting
    -- the Blizzard meter's EnemyDamageTaken view instead.
    if (not src or not next(src)) and EDM.useMeterAPI and field == "targets" and key == "damage"
       and actor and EDM.DetailWindow and EDM.DetailWindow.GetTargetsFromAPI then
        EDM.DetailWindow.currentInstance = instance
        EDM.DetailWindow.secretGUID = EDM.DetailWindow.ResolveGUID(actor)
        local okA, api = pcall(EDM.DetailWindow.GetTargetsFromAPI, EDM.DetailWindow, actor)
        if okA and api and #api > 0 then
            src = {}
            for i2, t in ipairs(api) do
                src[i2] = { name = t.name, damage = t.damage, _dps = t.dps, _pct = t.pct }
            end
        end
    end

    if not src or not next(src) then return nil end

    local arr, grand = {}, 0
    for _, t in pairs(src) do
        local v = t[key] or 0
        if v > 0 then
            arr[#arr + 1] = { name = t.name, amount = v, _dps = t._dps, _pct = t._pct }
            grand = grand + v
        end
    end
    if #arr == 0 then return nil end
    table.sort(arr, function(a, b2) return a.amount > b2.amount end)

    local seg
    if instance.segmentIndex == -1 then seg = DB.Data.overallSegment
    elseif instance.segmentIndex and instance.segmentIndex > 0 then seg = DB.Data.segments and DB.Data.segments[instance.segmentIndex]
    else seg = DB.Data.currentSegment end
    local dur = DB:GetSegmentDuration(seg)
    if dur == 0 then dur = 1 end

    local list = {}
    -- Mirrors the tooltip's target row pool; see TT.MAX_TARGET_ROWS.
    local targetCap = (UI.SpellTooltip and UI.SpellTooltip.MAX_TARGET_ROWS) or 10
    for i = 1, math.min(targetCap, #arr) do
        local t = arr[i]
        list[#list + 1] = {
            name = t.name or "?",
            amount = t.amount,
            amountText = Utils.FormatNumber(t.amount),
            dpsText = Utils.FormatNumber((t._dps and t._dps > 0) and t._dps or (t.amount / dur)),
            pctText = t._pct and string.format("%.1f%%", t._pct)
                or (grand > 0 and string.format("%.1f%%", (t.amount / grand) * 100) or ""),
        }
    end
    return list
end

-- Get spell data for tooltip — uses cached data from bar refresh, falls back to Database
function UI:GetTooltipSpells(bar, actor, instance)
    -- Safety net: drop stale cache if the bar was recycled to a different
    -- actor / mode / segment / session since the cache was populated.
    -- See UpdateBars for the rationale on including blzSessionId.
    -- SecretValue-safe: tostring() on a secret returns a secret string, and any
    -- subsequent string.format/== comparison taints execution. Sanitize first.
    local function _plain(v, fallback)
        if v == nil then return fallback end
        if issecretvalue and issecretvalue(v) then return fallback end
        return tostring(v)
    end
    local actorKey = _plain(actor and actor.guid, nil)
                  or _plain(actor and actor.name, nil)
                  or (bar and bar.plainGUID and tostring(bar.plainGUID))
                  or "?"
    local expectedKey = string.format("%s|%s|%s|%s",
        actorKey,
        _plain(instance and instance.mode, "?"),
        _plain(instance and instance.segmentIndex, "?"),
        _plain((instance and instance._blzSessionId)
              or (EDM.Core and EDM.Core.latestBlzSessionId), "?"))
    -- Only compare if both sides are plain strings — if _cachedKey somehow
    -- became secret, treat as mismatch and reset rather than tainting here.
    local cached = bar._cachedKey
    local cachedIsSecret = issecretvalue and cached and issecretvalue(cached)
    if cached and (cachedIsSecret or cached ~= expectedKey) then
        bar._cachedSpells = nil
        bar._cachedKey = expectedKey
    elseif not cached then
        bar._cachedKey = expectedKey
    end

    -- 1) Use cached spells from C_DamageMeter (populated during bar refresh or previous hover)
    if bar._cachedSpells and #bar._cachedSpells > 0 then
        -- Try to resolve any unresolved spell names (direct C_Spell call like other meters)
        if C_Spell and C_Spell.GetSpellInfo then
            for _, csp in ipairs(bar._cachedSpells) do
                if csp._unresolved and csp.spellID then
                    local spellInfo = C_Spell.GetSpellInfo(csp.spellID)
                    if spellInfo then
                        csp.name = spellInfo.name
                        csp.icon = spellInfo.iconID or csp.icon
                        csp._unresolved = false
                    end
                end
            end
        end
        return bar._cachedSpells
    end

    -- 2) Fallback: Database actor.abilities (Classic / Retail with CLEU data)
    local spells = {}
    if actor and actor.abilities and next(actor.abilities) then
        local isHealMode = (instance.mode == C.DISPLAY_MODE.HEALING_DONE or instance.mode == C.DISPLAY_MODE.HPS)
        local sortKey = isHealMode and "healing" or "damage"
        local segment
        if instance.segmentIndex == -1 then
            segment = DB.Data.overallSegment
        elseif instance.segmentIndex and instance.segmentIndex > 0 then
            segment = DB.Data.segments and DB.Data.segments[instance.segmentIndex]
        else
            segment = DB.Data.currentSegment
        end
        local duration = (segment and DB:GetSegmentDuration(segment)) or 1
        if duration <= 0 then duration = 1 end

        local sorted = {}
        for _, ab in pairs(actor.abilities) do
            if (ab[sortKey] or 0) > 0 then
                sorted[#sorted + 1] = ab
            end
        end
        table.sort(sorted, function(a, b) return (a[sortKey] or 0) > (b[sortKey] or 0) end)

        local resolvedCasts = ResolveCastSpells(actor, instance) or {}
        local tooltipMax = (EDM.db and EDM.db.profile.tooltip and EDM.db.profile.tooltip.maxSpells) or 30
        local total = 0
        for i = 1, math.min(tooltipMax, #sorted) do
            local ab = sorted[i]
            local val = ab[sortKey] or 0
            total = total + val
            local ic = nil
            if ab.spellId then
                local si = Utils.GetSpellInfo(ab.spellId)
                if si then ic = si.icon end
            end
            local ps = (duration > 0) and (val / duration) or 0
            spells[#spells + 1] = {
                name = ab.name or "Unknown",
                icon = ic or ab.icon,
                amount = val,
                amountText = Utils.FormatNumber(val),
                dpsText = Utils.FormatNumber(ps),
                castsText = CastCountText(resolvedCasts, ab.spellId),
            }
        end
        if total > 0 then
            for _, sp in ipairs(spells) do
                sp.pctText = string.format("%.1f%%", (sp.amount / total) * 100)
            end
        end
    end

    -- 3) Fallback: Fetch spell data from C_DamageMeter on demand (lazy, on hover)
    --    Handles the case where bars are rendered via C_DamageMeter (bar.actorData has
    --    empty abilities) but spell breakdown is available from the API session.
    --    Tries Current session first, then expired session via stored blzSessionId.
    -- Resolve the GUID BEFORE deciding whether to try. The gate used to demand
    -- a plain actor.guid, which is precisely the case ResolveActorGUID exists
    -- to rescue: in an arena the GUID from the meter API is a SecretValue, so
    -- the whole lazy fetch was skipped and the tooltip fell through to
    -- "Spell data unavailable during combat" — for the one situation where the
    -- resolver would have produced a usable GUID.
    local lazyGUID = (EDM.Core and EDM.Core.ResolveActorGUID and actor)
        and EDM.Core:ResolveActorGUID(actor) or nil
    if #spells == 0 and EDM.useMeterAPI and C_DamageMeter and C_DamageMeter.GetCombatSessionSourceFromType
       and lazyGUID then
        local enumType
        local DMT = Enum and Enum.DamageMeterType or {}
        if instance.mode == C.DISPLAY_MODE.DAMAGE_DONE or instance.mode == C.DISPLAY_MODE.DPS then
            enumType = DMT.DamageDone or 0
        elseif instance.mode == C.DISPLAY_MODE.HEALING_DONE or instance.mode == C.DISPLAY_MODE.HPS then
            enumType = DMT.HealingDone or 2
        end
        if enumType then
            local DST = Enum and Enum.DamageMeterSessionType or {}
            local spellSource

            -- Try Current session
            local sessionType = DST.Current or 1
            if instance.segmentIndex == -1 then
                sessionType = DST.Overall or 0
            end
            local apiGUID = lazyGUID
            local spOk
            spOk, spellSource = pcall(C_DamageMeter.GetCombatSessionSourceFromType, sessionType, enumType, apiGUID, nil)
            if not (spOk and spellSource and spellSource.combatSpells and #spellSource.combatSpells > 0) then
                spellSource = nil
            end

            -- Fallback: try expired session via stored blzSessionId
            if not spellSource and C_DamageMeter.GetCombatSessionSourceFromID then
                local expiredId = instance._blzSessionId
                    or (EDM.Core and EDM.Core.latestBlzSessionId)
                if expiredId then
                    spOk, spellSource = pcall(C_DamageMeter.GetCombatSessionSourceFromID, expiredId, enumType, apiGUID, nil)
                    if not (spOk and spellSource and spellSource.combatSpells and #spellSource.combatSpells > 0) then
                        spellSource = nil
                    end
                end
            end

            -- Build spell list from API data — same approach as the reference meter:
            -- read sp.amountPerSecond directly, no own derivation.
            if spellSource and spellSource.combatSpells and #spellSource.combatSpells > 0 then
                local raw = spellSource.combatSpells
                local spellTotal = 0
                local resolvedCasts2 = ResolveCastSpells(actor, instance) or {}
                local _ttMax = (EDM.db and EDM.db.profile.tooltip and EDM.db.profile.tooltip.maxSpells) or 30
                for si = 1, math.min(_ttMax, #raw) do
                    local sp = raw[si]
                    local spellName, spellIcon
                    local spellId = sp.spellID
                    if spellId and C_Spell and C_Spell.GetSpellInfo then
                        local spellInfo = C_Spell.GetSpellInfo(spellId)
                        if spellInfo then
                            spellName = spellInfo.name
                            spellIcon = spellInfo.iconID
                        end
                    end
                    if not spellName and sp.combatSpellDetails then
                        spellName = sp.combatSpellDetails.unitName
                        spellIcon = spellIcon or sp.combatSpellDetails.specIconID
                    end
                    if not spellName and sp.creatureName then
                        local cn = sp.creatureName
                        if not (issecretvalue and issecretvalue(cn)) then
                            spellName = cn
                        end
                    end
                    -- SecretValue-safe extraction: Utils.ResolveNumber handles
                    -- both plain numbers and tainted PvP values. Without this,
                    -- `spellTotal + amt` blew up with "attempt to perform
                    -- arithmetic on a secret number value" in arenas/BGs.
                    local amt = Utils.ResolveNumber(sp.totalAmount)
                    local ps  = Utils.ResolveNumber(sp.amountPerSecond)
                    spellTotal = spellTotal + amt
                    -- Skip zero-amount utility entries (Heroic Leap etc.)
                    if amt > 0 then
                        spells[#spells + 1] = {
                            name = spellName or ("Spell " .. si),
                            icon = spellIcon or 136243,
                            amount = amt,
                            amountText = Utils.FormatNumber(amt),
                            dpsText = Utils.FormatNumber(ps),
                            castsText = CastCountText(resolvedCasts2, spellId),
                            spellID = spellId,
                            _unresolved = (spellName == nil),
                        }
                    end
                end
                if spellTotal > 0 then
                    for _, csp in ipairs(spells) do
                        csp.pctText = string.format("%.1f%%", (csp.amount / spellTotal) * 100)
                    end
                end
                -- Cache for subsequent hovers (tagged with the cache key so a
                -- recycled bar invalidates correctly).
                bar._cachedSpells = spells
                bar._cachedKey = expectedKey
            end
        end
    end

    return spells
end

-- Show spell tooltip on bar hover
function UI:ShowBarTooltip(bar, actor, instance)
    if not actor or not instance then return end

    -- Get actor name (may be SecretValue during combat — use bar text as fallback)
    local actorName
    if actor.name and not (issecretvalue and issecretvalue(actor.name)) then
        -- Without the realm, like the bar the tooltip belongs to.
        actorName = tostring(Utils.RemoveRealmName(actor.name, actor.guid) or actor.name)
    elseif bar.nameText then
        actorName = bar.nameText:GetText() or "Unknown"
    else
        actorName = "Unknown"
    end

    local isHealMode = (instance.mode == C.DISPLAY_MODE.HEALING_DONE or instance.mode == C.DISPLAY_MODE.HPS)
    local barColor = isHealMode and {0.20, 0.80, 0.30, 0.55} or {0.80, 0.25, 0.20, 0.55}

    -- Class color
    local r, g, b = 0.8, 0.8, 0.8
    if actor.class then
        local cr, cg, cb = Utils.GetClassColor(actor.class)
        if cr then r, g, b = cr, cg, cb end
    end
    -- string.format, never `..`. In combat the name comes from the bar's
    -- FontString, which holds a SecretValue string, and concatenating one of
    -- those raises. That killed the whole tooltip on the first line that
    -- touched the name -- so hovering a bar in combat produced nothing at
    -- all, which is precisely when the combat notice below is needed.
    -- string.format("%s") handles a ConditionalString; `..` does not.
    local headerText = string.format("|cff%02x%02x%02x%s|r",
        r * 255, g * 255, b * 255, actorName or "Unknown")

    -- Deaths mode: show the death recap — the killing blow plus a play-by-play
    -- of the damage taken and heals in the seconds before death.
    if instance.mode == C.DISPLAY_MODE.DEATHS then
        -- Each bar is now one specific death, so recap THAT one rather than
        -- whichever was most recent for the player.
        local dlog = actor._death and { actor._death } or actor.deathLog
        if (not dlog or #dlog == 0) and actor.guid and not (issecretvalue and issecretvalue(actor.guid)) then
            local seg
            if instance.segmentIndex == -1 then seg = DB.Data.overallSegment
            elseif instance.segmentIndex and instance.segmentIndex > 0 then seg = DB.Data.segments and DB.Data.segments[instance.segmentIndex]
            else seg = DB.Data.currentSegment end
            if seg and seg.actors and seg.actors[actor.guid] then dlog = seg.actors[actor.guid].deathLog end
        end

        GameTooltip:SetOwner(bar, "ANCHOR_RIGHT")
        GameTooltip:AddLine(headerText)
        if dlog and #dlog > 0 then
            local d = dlog[1]  -- most recent death (inserted at the front)
            local deathT = d.timestamp or 0
            if d.spellName and d.spellName ~= "Unknown" then
                GameTooltip:AddDoubleLine(L("Killing Blow:") or "Killing Blow:",
                    string.format("%s  (-%s)", d.spellName, Utils.FormatNumber(d.damage or 0)),
                    0.9, 0.6, 0.2, 1, 0.45, 0.45)
                if d.killerName then
                    GameTooltip:AddDoubleLine(L("From:") or "From:", tostring(d.killerName), 0.7, 0.7, 0.7, 0.95, 0.8, 0.8)
                end
            end
            local hits = d.lastHits or {}
            if #hits > 0 then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(L("Last events before death:") or "Last events before death:", 0.85, 0.7, 0.35)
                local startIdx = math.max(1, #hits - 14)  -- last ~15 events
                for i = startIdx, #hits do
                    local ev = hits[i]
                    local rel = (ev.t and deathT > 0) and (ev.t - deathT) or 0
                    local amtStr = (ev.isHeal and "+" or "-") .. Utils.FormatNumber(ev.amount or 0)
                    local left = string.format("%.1fs  %s", rel, ev.spell or "?")
                    if ev.isHeal then
                        GameTooltip:AddDoubleLine(left, amtStr, 0.6, 0.7, 0.6, 0.4, 0.9, 0.45)
                    else
                        GameTooltip:AddDoubleLine(left, amtStr, 0.75, 0.7, 0.7, 1, 0.45, 0.45)
                    end
                end
            elseif not (d.spellName and d.spellName ~= "Unknown") then
                GameTooltip:AddLine(L("No death detail recorded") or "No death detail recorded", 0.5, 0.5, 0.5)
            end
            if #dlog > 1 then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(string.format(L("(%d deaths this segment)") or "(%d deaths this segment)", #dlog), 0.5, 0.5, 0.5)
            end
        else
            GameTooltip:AddLine(L("No deaths recorded") or "No deaths recorded", 0.5, 0.5, 0.5)
        end
        GameTooltip:Show()
        return
    end

    -- Interrupts / Dispels mode: show WHICH spell was used how often, and what
    -- it interrupted/removed. The data is tracked per actor; the bar's actor
    -- may be a minimal stub, so fall back to the segment actor by GUID.
    if instance.mode == C.DISPLAY_MODE.INTERRUPTS or instance.mode == C.DISPLAY_MODE.DISPELS then
        local isInt = (instance.mode == C.DISPLAY_MODE.INTERRUPTS)
        local field = isInt and "interruptSpells" or "dispelSpells"
        local list = actor[field]
        if (not list or not next(list)) and actor.guid and not (issecretvalue and issecretvalue(actor.guid)) then
            local seg
            if instance.segmentIndex == -1 then seg = DB.Data.overallSegment
            elseif instance.segmentIndex and instance.segmentIndex > 0 then seg = DB.Data.segments and DB.Data.segments[instance.segmentIndex]
            else seg = DB.Data.currentSegment end
            local segActor = seg and seg.actors and seg.actors[actor.guid]
            list = segActor and segActor[field]
        end

        GameTooltip:SetOwner(bar, "ANCHOR_RIGHT")
        GameTooltip:AddLine(headerText)
        if list and next(list) then
            local sorted = {}
            for _, data in pairs(list) do sorted[#sorted + 1] = data end
            table.sort(sorted, function(a, b2) return (a.count or 0) > (b2.count or 0) end)
            GameTooltip:AddLine(" ")
            for i = 1, math.min(10, #sorted) do
                local sp = sorted[i]
                GameTooltip:AddDoubleLine(sp.name or "?", "x" .. (sp.count or 0), 0.9, 0.9, 0.95, 1, 0.82, 0.25)
                local what = isInt and sp.interruptedSpell or sp.removedSpell
                if what and what ~= "Unknown" then
                    GameTooltip:AddLine("   " .. (isInt and (L("Interrupted:") or "Interrupted:") or (L("Removed:") or "Removed:")) .. " " .. what, 0.55, 0.60, 0.70)
                end
            end
        else
            GameTooltip:AddLine(isInt and (L("No interrupts recorded") or "No interrupts recorded")
                or (L("No dispels recorded") or "No dispels recorded"), 0.5, 0.5, 0.5)
        end
        GameTooltip:Show()
        return
    end

    -- Enemy Damage Taken: show which players damaged this enemy
    if instance.mode == C.DISPLAY_MODE.ENEMY_DAMAGE_TAKEN and actor.sources then
        local sources = {}
        local totalDmg = actor.damageTaken or 0
        local segment = DB.Data and DB.Data.currentSegment
        for srcGUID, srcData in pairs(actor.sources) do
            -- Look up class from segment actors for proper icon
            local srcActor = segment and segment.actors and segment.actors[srcGUID]
            local srcClass = srcActor and srcActor.class or "UNKNOWN"
            local srcIcon = Utils.GetClassIcon(srcClass)
            table.insert(sources, {
                name = srcData.name or "Unknown",
                icon = srcIcon,
                amount = srcData.damage or 0,
                hits = srcData.hits or 0,
                amountText = Utils.FormatNumber(srcData.damage or 0),
                pctText = totalDmg > 0 and string.format("%.1f%%", ((srcData.damage or 0) / totalDmg) * 100) or "0%",
                dpsText = "",
            })
        end
        table.sort(sources, function(a, b2) return a.amount > b2.amount end)
        if #sources > 0 then
            local subHeader = Utils.FormatNumber(totalDmg) .. " total damage taken"
            self.SpellTooltip:Show(bar, headerText, subHeader, sources, {0.80, 0.25, 0.20, 0.55}, false)
            return
        end
        GameTooltip:SetOwner(bar, "ANCHOR_RIGHT")
        GameTooltip:AddLine(actorName, r, g, b)
        GameTooltip:AddLine(L("No source data available") or "No source data available", 0.5, 0.5, 0.5)
        GameTooltip:Show()
        return
    end

    -- Modes with no bespoke tooltip above: report the metric actually on
    -- screen instead of silently describing damage done.
    local simple = SIMPLE_MODE_TOOLTIP[instance.mode]
    if simple then
        GameTooltip:SetOwner(bar, "ANCHOR_RIGHT")
        GameTooltip:AddLine(headerText)
        local modeName = C.DISPLAY_MODE_NAMES[instance.mode]
        local raw = actor[simple.field] or 0

        -- Uptime is quoted as a share of the fight, the way the reference
        -- meter does it ("1m 23s (98.4%)"): what matters is how much of the
        -- encounter the aura was up, not how it compares to your other auras.
        local fightSecs = 0
        if simple.kind == "time" then
            local seg
            if instance.segmentIndex == -1 then seg = DB.Data.overallSegment
            elseif instance.segmentIndex and instance.segmentIndex > 0 then
                seg = DB.Data.segments and DB.Data.segments[instance.segmentIndex]
            else seg = DB.Data.currentSegment end
            fightSecs = seg and DB:GetSegmentDuration(seg) or 0
        end
        local function timeText(v)
            local s = Utils.FormatTime(v)
            if fightSecs > 0 then
                local pct = v / fightSecs * 100
                if pct > 100 then pct = 100 end
                return string.format("%s (%.1f%%)", s, pct)
            end
            return s
        end

        local shown
        if simple.kind == "count" then
            shown = tostring(math.floor(tonumber(tostring(raw)) or 0))
        elseif simple.kind == "time" then
            shown = timeText(tonumber(tostring(raw)) or 0)
        else
            shown = Utils.FormatNumber(raw)
        end
        GameTooltip:AddDoubleLine(L(modeName) or modeName, shown, 0.8, 0.8, 0.8, 1, 1, 1)

        -- Per-spell rows where the mode has them. Entry values are either a
        -- bare number (potionList is spellId -> count) or a row table, so both
        -- shapes are handled.
        local list = simple.list and actor[simple.list]
        if list and next(list) then
            local key = simple.listKey or "count"
            local rows = {}
            for spellId, entry in pairs(list) do
                local v, nm, ic
                if type(entry) == "table" then
                    v, nm, ic = entry[key] or 0, entry.name, entry.icon
                else
                    v = tonumber(tostring(entry)) or 0
                end
                if not nm and Utils.GetSpellInfo then
                    local si = Utils.GetSpellInfo(spellId)
                    if si then nm, ic = si.name, ic or si.icon end
                end
                if v > 0 then
                    rows[#rows + 1] = { name = nm or ("Spell " .. tostring(spellId)), v = v }
                end
            end
            table.sort(rows, function(a, b2) return a.v > b2.v end)
            if #rows > 0 then
                GameTooltip:AddLine(" ")
                local maxRows = (EDM.db and EDM.db.profile.tooltip and EDM.db.profile.tooltip.maxSpells) or 30
                for i = 1, math.min(maxRows, #rows) do
                    local row = rows[i]
                    local valText = (simple.kind == "time") and timeText(row.v)
                        or (simple.kind == "count") and tostring(math.floor(row.v))
                        or Utils.FormatNumber(row.v)
                    GameTooltip:AddDoubleLine(row.name, valText, 0.75, 0.75, 0.75, 0.9, 0.9, 0.9)
                end
            end
        end

        GameTooltip:Show()
        return
    end

    -- Casts mode: build tooltip from castSpells instead of abilities
    local castsModeData = instance.mode == C.DISPLAY_MODE.CASTS and ResolveCastSpells(actor, instance)
    if castsModeData and next(castsModeData) then
        local sorted = {}
        for spellId, data in pairs(castsModeData) do
            sorted[#sorted + 1] = { spellId = spellId, name = data.name, icon = data.icon, count = data.count or 0 }
        end
        table.sort(sorted, function(a, b2) return a.count > b2.count end)
        local totalCasts = actor.casts or 0
        local tooltipMax = (EDM.db and EDM.db.profile.tooltip and EDM.db.profile.tooltip.maxSpells) or 30
        local castSpells = {}
        for i = 1, math.min(tooltipMax, #sorted) do
            local sp = sorted[i]
            local ic = sp.icon
            if sp.spellId and Utils.GetSpellInfo then
                local si = Utils.GetSpellInfo(sp.spellId)
                if si then ic = si.icon or ic end
            end
            castSpells[#castSpells + 1] = {
                name = sp.name or "?",
                icon = ic,
                amount = sp.count,
                amountText = "",
                castsText = tostring(sp.count),
                pctText = totalCasts > 0 and string.format("%.1f%%", (sp.count / totalCasts) * 100) or "0%",
                dpsText = "",
            }
        end
        local subHeader = totalCasts .. " total casts"
        self.SpellTooltip:Show(bar, headerText, subHeader, castSpells, {0.30, 0.50, 0.85, 0.55}, false,
            BuildTargetList(actor, instance, "targets", "damage"))
        return
    end

    -- Get spell breakdown (cached during bar refresh, or from DB)
    local spells = self:GetTooltipSpells(bar, actor, instance)

    if not spells or #spells == 0 then
        GameTooltip:SetOwner(bar, "ANCHOR_RIGHT")
        GameTooltip:AddLine(actorName, r, g, b)
        if EDM.useMeterAPI and InCombatLockdown() then
            GameTooltip:AddLine(L("Spell data unavailable during combat") or "Spell data unavailable during combat", 0.9, 0.6, 0.2)
            GameTooltip:AddLine(L("(Blizzard API limitation)") or "(Blizzard API limitation)", 0.5, 0.5, 0.5)
        else
            GameTooltip:AddLine(L("No spell data available") or "No spell data available", 0.5, 0.5, 0.5)
        end
        GameTooltip:Show()
        return
    end

    -- Top-3 targets/sources section, mode-aware:
    --   healing-ish modes  → heal targets
    --   damage-taken modes → SOURCES (who hit this player)
    --   everything else    → damage targets
    local targetsList, targetsTitle
    do
        local m = instance.mode
        if m == C.DISPLAY_MODE.HEALING_DONE or m == C.DISPLAY_MODE.HPS
           or m == C.DISPLAY_MODE.OVERHEALING or m == C.DISPLAY_MODE.HEALING_TAKEN
           or m == C.DISPLAY_MODE.ABSORBS then
            targetsList = BuildTargetList(actor, instance, "targets", "healing")
        elseif m == C.DISPLAY_MODE.DAMAGE_TAKEN or m == C.DISPLAY_MODE.AVOIDABLE_DAMAGE_TAKEN then
            targetsList = BuildTargetList(actor, instance, "sources", "damage")
            targetsTitle = L("Sources") or "Sources"
        else
            targetsList = BuildTargetList(actor, instance, "targets", "damage")
        end
    end

    -- In combat on Retail the meter API hands out secret values, so parts of
    -- this can be thin or missing — percentages, targets, the odd spell. The
    -- note used to appear only when the list came back completely empty,
    -- which meant partial data looked like wrong data with no explanation.
    -- Say it whenever combat is the reason, and let the numbers speak
    -- otherwise.
    local subHeader = ""
    if EDM.useMeterAPI and InCombatLockdown() then
        -- Amber, the same warning colour the no-data tooltip already uses.
        -- Coloured inline rather than through the FontString so the neutral
        -- subheaders ("2.4M total damage taken") keep their quiet grey.
        subHeader = string.format("|cffff9d2e%s|r",
            L("Limited during combat (Blizzard API)") or "Limited during combat (Blizzard API)")
    end

    self.SpellTooltip:Show(bar, headerText, subHeader, spells, barColor, isHealMode, targetsList, targetsTitle)
end

function UI:HideBarTooltip()
    if self.SpellTooltip then self.SpellTooltip:Hide() end
    GameTooltip:Hide()
end

-- Find the "primary" window: the one bound to mainFrame, else the lowest id.
-- Used by the chat report so it reports whatever the user is actually looking at.
function UI:GetPrimaryInstance()
    if self.mainFrame then
        for _, inst in pairs(self.instances) do
            if inst.frame == self.mainFrame then return inst end
        end
    end
    local best, bestId
    for id, inst in pairs(self.instances) do
        if not bestId or id < bestId then best, bestId = inst, id end
    end
    return best
end

-- The game's session a window shows, for a report. Same choice as the render
-- (UpdateFromDamageMeter): overall, current, or the viewed fight by its own id.
-- Returns "ok" + session + duration, "secret" while the game hides the numbers, or
-- "none" when there is no session to read and the saved fight has to answer.
function UI:ReadReportSession(instance, enumType)
    if not (EDM.useMeterAPI and C_DamageMeter and C_DamageMeter.GetCombatSessionFromType) then return "none" end
    local DST = Enum and Enum.DamageMeterSessionType or {}
    local segIndex = instance and instance.segmentIndex or 0
    local ok, session, sessionType, sessionId
    if segIndex > 0 then
        local seg = DB.Data.segments and DB.Data.segments[segIndex]
        sessionId = seg and seg.blzSessionId
        if not sessionId or not C_DamageMeter.GetCombatSessionFromID then return "none" end
        ok, session = pcall(C_DamageMeter.GetCombatSessionFromID, sessionId, enumType)
    else
        sessionType = segIndex == -1 and (DST.Overall or 0) or (DST.Current or 1)
        ok, session = pcall(C_DamageMeter.GetCombatSessionFromType, sessionType, enumType)
    end
    if not ok or not session or Utils.IsUnreadableTable(session) then return "none" end
    local sources = session.combatSources
    if not sources or Utils.IsUnreadableTable(sources) or #sources == 0 then return "none" end
    if issecretvalue then
        if issecretvalue(session.totalAmount) then return "secret" end
        for _, s in ipairs(sources) do
            if issecretvalue(s.totalAmount) or issecretvalue(s.name) then return "secret" end
        end
    end
    return "ok", session, Utils.SessionDuration(session, sessionType, sessionId)
end

-- The saved fight a window shows.
function UI:GetReportSegment(instance)
    local segIndex = instance and instance.segmentIndex or 0
    if segIndex == -1 then return DB.Data.overallSegment end
    if segIndex > 0 then return DB.Data.segments and DB.Data.segments[segIndex] end
    return DB.Data.currentSegment
end

-- Build report rows for the chat report, from the window the report was opened
-- on and the fight it shows. On clients with the game's meter that is the session
-- the bars are drawn from, as in the reference; the saved fight only answers when
-- there is none. It used to be the other way round: during a fight the saved one
-- is empty or still the last one, and that went to chat.
--   reportMode: "damage" | "healing" | "window" (the mode the window shows)
-- Returns: rows = { {name=, value=, perSecond=}, ... } (desc), total, totalPS,
--          duration, source ("db" | "meter" | "secret" | "none")
local REPORT_DB_FIELD = {
    [C.DISPLAY_MODE.DAMAGE_DONE] = "damage", [C.DISPLAY_MODE.DPS] = "damage",
    [C.DISPLAY_MODE.HEALING_DONE] = "healing", [C.DISPLAY_MODE.HPS] = "healing",
    [C.DISPLAY_MODE.DAMAGE_TAKEN] = "damageTaken", [C.DISPLAY_MODE.ABSORBS] = "absorbs",
    [C.DISPLAY_MODE.INTERRUPTS] = "interrupts", [C.DISPLAY_MODE.DISPELS] = "dispels",
}

function UI:BuildReportData(reportMode, reportCount, instance)
    reportCount = reportCount or 5
    instance = instance or self:GetPrimaryInstance()
    local DMT = Enum and Enum.DamageMeterType or {}

    local displayMode, enumType
    if reportMode == "window" then
        displayMode = instance and instance.mode or C.DISPLAY_MODE.DAMAGE_DONE
        -- What the window last drew, if it drew this mode from the meter.
        if instance and instance._blzMode == displayMode then enumType = instance._blzEnumType end
        -- The rate modes list the same players; the rate is in every row anyway.
        if enumType ~= nil and enumType == DMT.Dps then enumType = DMT.DamageDone or 0 end
        if enumType ~= nil and enumType == DMT.Hps then enumType = DMT.HealingDone or 2 end
    elseif reportMode == "healing" then
        displayMode, enumType = C.DISPLAY_MODE.HEALING_DONE, DMT.HealingDone or 2
    else
        displayMode, enumType = C.DISPLAY_MODE.DAMAGE_DONE, DMT.DamageDone or 0
    end

    local rows, total = {}, 0
    local segment = self:GetReportSegment(instance)
    local duration = segment and DB:GetSegmentDuration(segment) or 0
    if duration == 0 then duration = 1 end

    -- 1) The game's session
    if enumType ~= nil then
        local state, session, secs = self:ReadReportSession(instance, enumType)
        if state == "secret" then return rows, 0, 0, duration, "secret" end
        if state == "ok" then
            if secs and secs > 0 then duration = secs end
            for i = 1, math.min(reportCount, #session.combatSources) do
                local s = session.combatSources[i]
                local amount = tonumber(s.totalAmount) or 0
                if amount > 0 or reportMode == "window" then
                    rows[#rows + 1] = {
                        name = Utils.RemoveRealmName(s.name, s.sourceGUID) or "Unknown",
                        value = amount,
                        perSecond = amount / duration,
                    }
                end
            end
            total = tonumber(session.totalAmount) or 0
            if #rows > 0 then return rows, total, total / duration, duration, "meter" end
        end
    end

    -- 2) The saved fight (always on Classic)
    local field = REPORT_DB_FIELD[displayMode]
    if segment and field then
        local actors = DB:GetSortedActors(segment, displayMode) or {}
        for i, actor in ipairs(actors) do
            local value = tonumber(actor[field]) or 0
            total = total + value
            if i <= reportCount and value > 0 then
                rows[#rows + 1] = { name = Utils.RemoveRealmName(actor.name, actor.guid) or "Unknown", value = value, perSecond = value / duration }
            end
        end
        if field == "damage" and (segment.totalDamage or 0) > 0 then total = segment.totalDamage end
        if field == "healing" and (segment.totalHealing or 0) > 0 then total = segment.totalHealing end
        if #rows > 0 then return rows, total, total / duration, duration, "db" end
    end

    return rows, total, total / duration, duration, "none"
end

-- Update all instances
function UI:UpdateAll()
    for _, instance in pairs(self.instances) do
        if instance.frame and instance.frame:IsShown() then
            -- pcall prevents one broken instance from stopping all updates
            local ok, err = pcall(instance.UpdateBars, instance)
            -- After the bars, not before: the legend measures a real bar to
            -- align "Player" over the name, and on the first draw no bar
            -- exists yet.
            if instance.UpdateColumnHeader then
                pcall(instance.UpdateColumnHeader, instance)
            end
            if not ok and Utils and Utils.LogError then
                Utils.LogError("UI", "UpdateBars[" .. (instance.id or "?") .. "]: " .. tostring(err))
            end
        end
    end
end

-- Flash a bar (crit flash effect)
function UI:FlashBar(guid)
    local flashEnabled = EDM.db and EDM.db.profile.bars.flashOnCrit
    if not flashEnabled then return end
    for _, instance in pairs(self.instances) do
        if instance.bars then
            for _, bar in ipairs(instance.bars) do
                if bar:IsShown() and bar.actorData and bar.actorData.guid == guid then
                    if bar._flashAG and not bar._flashAG:IsPlaying() then
                        bar._flashAG:Play()
                    end
                end
            end
        end
    end
end

-- Crit flash is now handled directly by Parser_Classic.lua (no separate CLEU frame needed).
-- This avoids ADDON_ACTION_FORBIDDEN entirely since we piggyback on the existing CLEU handler.
function UI:RegisterCritFlash()
    -- No-op: crit detection is done in Parser_Classic:ProcessDamage()
end

-- Refresh all (force full redraw by invalidating caches first)
function UI:Refresh()
    for _, instance in pairs(self.instances) do
        instance:InvalidateBarCache()
    end
    self:UpdateAll()
end

-- Retail combat mode: render from C_DamageMeter API.
-- Secret Values can't be compared in Lua, but SetText/SetValue handle them.
function UI:UpdateFromDamageMeter(duration)
    if not C_DamageMeter or not C_DamageMeter.GetCombatSessionFromType then return end

    local DST = Enum and Enum.DamageMeterSessionType or {}

    for _, instance in pairs(self.instances) do
        if instance.frame and instance.frame:IsShown() then
            -- Determine Blizzard session type based on instance's segmentIndex
            local sessionType, sessionId
            if instance.segmentIndex == -1 then
                sessionType = DST.Overall or 0
            elseif instance.segmentIndex > 0 then
                -- Past fight: read the session of whatever fight sits at this
                -- position now (a new pull moves the list along, and a fight
                -- learns its session only when it ends).
                local segs = EDM.Database and EDM.Database.Data and EDM.Database.Data.segments
                local seg = segs and segs[instance.segmentIndex]
                instance.blzSessionId = seg and seg.blzSessionId or nil
                if instance.blzSessionId then
                    sessionType = "expired"
                    sessionId = instance.blzSessionId
                else
                    -- No session known (still running, or from before a reload)
                    pcall(instance.UpdateBars, instance)
                    sessionType = nil
                end
            else
                sessionType = DST.Current or 1
            end
            if sessionType then
                local ok, result = pcall(Instance.UpdateBarsFromDamageMeter, instance, sessionType, duration, sessionId)
                if not ok then
                    -- Record it, don't just whisper into the debug log. A throw
                    -- here is indistinguishable from "no data" downstream: both
                    -- end in the empty state. This went unnoticed for three
                    -- releases because Utils.Debug is off by default while
                    -- LogError always stores and surfaces in /edm diag.
                    local Utils = EDM.Utils
                    if Utils and Utils.LogError then
                        Utils.LogError("RENDER", "UpdateBarsFromDamageMeter:", tostring(result))
                    elseif Utils and Utils.Debug then
                        Utils.Debug("UpdateBarsFromDamageMeter error:", tostring(result))
                    end
                end
                -- If C_DamageMeter had no data (returned false), fall back to database
                -- rendering. Not when the bars of this tick are already up and only
                -- something after them failed: during a fight the database is empty,
                -- and that would swap them for "Waiting for combat".
                local painted = instance._rowsPaintedAt == GetTime()
                if (not ok and not painted) or result == false then
                    pcall(instance.UpdateBars, instance)
                end
            end
        end
    end
end

-- Rewritten to match the reference meter live-combat render pattern.
-- Key design: ONE code path for both SecretValues and plain values.
-- StatusBar:SetMinMaxValues/SetValue and FontString:SetText handle both natively.
-- No isSecret branching for bar width. No sorting (API returns sorted).
-- Spell cache built lazily on tooltip hover, NOT every tick.
function Instance:UpdateBarsFromDamageMeter(sessionType, duration, sessionId)
    if not self.frame then return false end
    if not C_DamageMeter or not C_DamageMeter.GetCombatSessionFromType then return false end

    -- Map display mode to DamageMeterType enum (like other meters a display map)
    local enumType
    local isDPS = (self.mode == C.DISPLAY_MODE.DPS or self.mode == C.DISPLAY_MODE.HPS)
    local DMT = Enum and Enum.DamageMeterType or {}

    if self.mode == C.DISPLAY_MODE.DAMAGE_DONE then
        enumType = DMT.DamageDone or 0
    elseif self.mode == C.DISPLAY_MODE.DPS then
        enumType = DMT.Dps or 1
    elseif self.mode == C.DISPLAY_MODE.HEALING_DONE then
        enumType = DMT.HealingDone or 2
    elseif self.mode == C.DISPLAY_MODE.HPS then
        enumType = DMT.Hps or 3
    elseif self.mode == C.DISPLAY_MODE.DAMAGE_TAKEN then
        enumType = DMT.DamageTaken
        if enumType == nil then self:UpdateBars(); return end
    elseif self.mode == C.DISPLAY_MODE.ABSORBS then
        enumType = DMT.Absorbs or 4
    elseif self.mode == C.DISPLAY_MODE.INTERRUPTS then
        enumType = DMT.Interrupts or 5
    elseif self.mode == C.DISPLAY_MODE.DISPELS then
        enumType = DMT.Dispels or 6
    elseif self.mode == C.DISPLAY_MODE.DEATHS then
        enumType = DMT.Deaths
        if enumType == nil then self:UpdateBars(); return end
    elseif self.mode == C.DISPLAY_MODE.ENEMY_DAMAGE_TAKEN then
        enumType = DMT.EnemyDamageTaken or 8
    elseif self.mode == C.DISPLAY_MODE.AVOIDABLE_DAMAGE_TAKEN then
        enumType = DMT.AvoidableDamageTaken or 9
    else
        self:UpdateBars()
        return
    end

    -- Enemy toggle: remap to EnemyDamageTaken when showEnemies is active.
    -- C_DamageMeter.EnemyDamageTaken shows all enemy players and how much
    -- damage they took — effectively an "enemy scoreboard" for PvP.
    -- Works for damage modes; healing/utility modes stay unchanged.
    if self.showEnemies then
        local enemyEnum = DMT.EnemyDamageTaken or 8
        if self.mode == C.DISPLAY_MODE.DAMAGE_DONE
        or self.mode == C.DISPLAY_MODE.DPS
        or self.mode == C.DISPLAY_MODE.DAMAGE_TAKEN then
            enumType = enemyEnum
        end
        -- For healing modes, EnemyDamageTaken still gives a useful PvP view
        -- (which enemy took damage) — enable it for all modes
        if self.mode == C.DISPLAY_MODE.HEALING_DONE
        or self.mode == C.DISPLAY_MODE.HPS then
            enumType = enemyEnum
        end
    end

    -- the reference meter pattern: GetCombatSessionFromType for Current/Overall,
    -- GetCombatSessionFromID for expired/historical sessions.
    local session
    local sok, sres
    -- Every call builds a fresh table of all sources. Several windows showing
    -- the same session and type (a very common layout: Damage and DPS side by
    -- side, or one per segment) used to pay for that once each per tick. Within
    -- one frame the answer cannot differ, so it is fetched once and shared;
    -- readers here never write to it.
    local memo = UI._sessionMemo
    if not memo then memo = {}; UI._sessionMemo = memo end
    local frameNow = GetTime()
    if UI._sessionMemoAt ~= frameNow then
        wipe(memo)
        UI._sessionMemoAt = frameNow
    end
    local memoKey = tostring(sessionType) .. "|" .. tostring(enumType) .. "|" .. tostring(sessionId)
    local memoHit = memo[memoKey]
    if memoHit ~= nil then
        sok, sres = true, memoHit
    elseif sessionType == "expired" and sessionId and C_DamageMeter.GetCombatSessionFromID then
        sok, sres = pcall(C_DamageMeter.GetCombatSessionFromID, sessionId, enumType)
    else
        sok, sres = pcall(C_DamageMeter.GetCombatSessionFromType, sessionType, enumType)
    end
    if sok and sres and memoHit == nil then memo[memoKey] = sres end
    if sok then session = sres end
    -- v2.4.25 (revert of 2.4.23): if the session has no combatSources,
    -- bail silently. No synthesis, no CLEU fallback.
    -- This is how every other meter behaves and matches user
    -- expectations for the "nothing happens during the SecretValue
    -- phase" period that Blizzard's API design produces.
    if not session or not session.combatSources then return false end
    -- No issecrettable test here, as in the reference's render: it is also true
    -- for tables that read normally and only hand out secrets, and answering "no
    -- data" for those showed "Waiting for combat" through the whole fight. A table
    -- that really refuses raises below, and the caller records that.

    local sources = session.combatSources
    local sourceCount = #sources
    if sourceCount == 0 then return false end

    -- Use session.durationSeconds from C_DamageMeter (like other meters)
    -- A secret one is never kept: the rate and percent columns compare it, and
    -- the window's timer would read 0:00 for the whole fight.
    local sessionSecs = Utils.SessionDuration(session, sessionType, sessionId)
    if sessionSecs then
        duration = sessionSecs
    end

    -- Store active Blizzard session info on instance for tooltip/detail window
    self._blzSessionType = sessionType
    self._blzSessionId = sessionId
    self._blzEnumType = enumType
    self._blzMode = self.mode

    -- Session-level values — passed DIRECTLY to widgets.
    -- WoW handles SecretValues AND plain values identically via SetMinMaxValues/SetValue.
    local topValue = session.maxAmount
    local sessionTotal = session.totalAmount

    -- Detect secret state (needed only for text formatting, NOT bar width)
    local isSecret = issecretvalue and (issecretvalue(sessionTotal) or issecretvalue(topValue))

    local maxBars = (EDM.db and EDM.db.profile.display.maxBars) or 25
    local barCount = sourceCount
    if barCount > maxBars then barCount = maxBars end

    -- Read bar display settings once
    local barSettings = EDM.db and EDM.db.profile.bars or {}
    local displaySettings = EDM.db and EDM.db.profile.display or {}
    local colorSettings = EDM.db and EDM.db.profile.colors or {}
    local showRank = barSettings.showRank ~= false
    local showValue = barSettings.showValue ~= false
    local showPerSecond = barSettings.showPerSecond ~= false
    local showPercent = barSettings.showPercent ~= false
    local showIcon = barSettings.showIcon ~= false

    -- Smart abbreviation. For SecretValues, FIRST try ResolveNumber's
    -- byte-rebuild to get a plain number and format it normally — Blizzard's
    -- AbbreviateNumbers doesn't round below 1000, which spammed raw floats
    -- like "186.56896551724 DPS" into the bars during combat (values snap to
    -- clean "185" only after combat once they stop being secret). Only if the
    -- rebuild fails do we fall back to AbbreviateNumbers.
    local numberFmt = (EDM.db and EDM.db.profile.display and EDM.db.profile.display.numberFormat) or "SHORT"
    -- AbbreviateNumbers only shortens values of 1000 and up; anything below
    -- it hands back untouched. For a rate that is a fraction — 330.371428…
    -- HPS — that lands on the bar in full. Trim the decimals at string level,
    -- since by this point the value is an unresolvable secret and cannot be
    -- rounded arithmetically. pcall-guarded: a secret string may refuse
    -- inspection, in which case we keep what we had.
    local function TrimFraction(str)
        local ok, trimmed = pcall(function()
            local t = tostring(str)
            return t:match("^(%-?%d+)%.%d+$") or t
        end)
        if ok and trimmed then return trimmed end
        return str
    end

    local function Abbr(v)
        if v == nil then return "0" end
        if issecretvalue and issecretvalue(v) then
            local n = Utils.ResolveNumber(v)
            if n and n > 0 then
                return Utils.FormatNumber(n, numberFmt)
            end
            -- Through the configured breakpoints and decimals; a bare
            -- AbbreviateNumbers(v) printed whatever fraction the client's
            -- default config leaves, which is what showed in combat.
            return TrimFraction(Utils.AbbreviateSecret(v))
        end
        return Utils.FormatNumber(v, numberFmt)
    end

    -- ExponentialEaseOut interpolation — same as the reference meter
    local interpol = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut

    -- Pre-compute total for percentages.
    --
    -- Only when the values are readable. 2.30.2 tried resolving the secrets
    -- here instead, on the theory that the byte-rebuild would recover them --
    -- it does not for these, the percent column stayed empty, and the only
    -- result was a rebuild per source per tick for nothing. The honest answer
    -- to "why is this blank in combat" is the notice in the tooltip, not a
    -- number we cannot compute.
    local total, topPlain = 0, 0
    if not isSecret then
        for _, s in ipairs(sources) do
            local v = tonumber(tostring(s.totalAmount or 0)) or 0
            total = total + v
            if v > topPlain then topPlain = v end
        end
        if isDPS and duration and duration > 0 then
            total = total / duration
            topPlain = topPlain / duration
        end
    end
    -- What the percent column divides by: the total, or the top player when the
    -- percent type is 2 (see the other render path).
    local percentBase = (displaySettings.percentType == 2) and topPlain or total

    local isDamageDone = (self.mode == C.DISPLAY_MODE.DAMAGE_DONE)
    local isHealingDone = (self.mode == C.DISPLAY_MODE.HEALING_DONE)
    -- When showEnemies is active and we remapped to EnemyDamageTaken,
    -- treat the view as "damage done" for value text labels (DPS, not HPS)
    if self.showEnemies and (isHealingDone or self.mode == C.DISPLAY_MODE.HPS) then
        isDamageDone = true
        isHealingDone = false
    end
    -- Label for the per-second part. Reads HPS only for the healing views, and
    -- respects the remap above, where an HPS view becomes enemy damage taken.
    local rateIsHealing = isHealingDone or (self.mode == C.DISPLAY_MODE.HPS and not isDamageDone)
    local playerGUID = UnitGUID("player")

    -- Sources are ALREADY SORTED by Blizzard API — do NOT re-sort (the reference meter doesn't).
    -- "My Bar First" only moves your own row to the top (isLocalPlayer is
    -- never protected); every row keeps its real rank. The same setting on
    -- the database path is in Instance:UpdateBars.
    local order = {}
    for k = 1, sourceCount do order[k] = k end
    if barSettings.myBarFirst and sourceCount > 1 then
        for k = 2, sourceCount do
            local src = sources[k]
            if src and not (issecretvalue and issecretvalue(src.isLocalPlayer)) and src.isLocalPlayer then
                table.insert(order, 1, table.remove(order, k))
                break
            end
        end
    end
    local function renderRow(pos)
        local i = order[pos]        -- the source's real rank
        local s = sources[i]
        local bar = self:GetBar(pos)

        -- classFilename and isLocalPlayer are documented as never secret, but a
        -- flagged table makes whatever it hands out secret, and both are used as
        -- keys and in tests below.
        local class = s.classFilename
        if issecretvalue and issecretvalue(class) then class = nil end
        local isLocal = s.isLocalPlayer
        if issecretvalue and issecretvalue(isLocal) then isLocal = false end
        local name = s.name

        bar.sourceData = s
        bar.plainGUID = isLocal and playerGUID or nil

        -- Minimal actor data for tooltip (spell cache built lazily on hover)
        bar.actorData = {
            name = name, class = class,
            guid = isLocal and playerGUID or s.sourceGUID,
            isLocalPlayer = isLocal,
            damage = 0, healing = 0, absorbs = 0,
            overhealing = 0, damageTaken = 0, healingTaken = 0,
            deaths = 0, interrupts = 0, dispels = 0, abilities = {},
        }

        -- === BAR WIDTH (the reference meter pattern: ONE path for both plain and secret) ===
        -- SetMinMaxValues + SetValue handle SecretValues natively.
        -- Always use totalAmount for bar width: topValue (session.maxAmount) is a
        -- total, so using amountPerSecond would produce a ~1% fill (unit mismatch).
        -- Proportions are identical since all actors share the same combat duration.
        bar._animating = false
        local value = s.totalAmount
        if interpol and topValue then
            bar.statusBar:SetMinMaxValues(0, topValue, interpol)
            bar.statusBar:SetValue(value, interpol)
        elseif topValue then
            bar.statusBar:SetMinMaxValues(0, topValue)
            bar.statusBar:SetValue(value)
        else
            bar.statusBar:SetMinMaxValues(0, 1)
            bar.statusBar:SetValue(0)
        end

        -- === CLASS COLOR (classFilename is NeverSecret) ===
        local r, g, b = Utils.GetClassColor(class)
        local useClassColorBars = colorSettings.classColorBars ~= false
        local topRC = colorSettings.useRankColors and i <= 3 and (colorSettings.rankColors or {})[i]
        if topRC then
            bar.statusBar:SetStatusBarColor(topRC.r, topRC.g, topRC.b, 1)
        elseif useClassColorBars then
            bar.statusBar:SetStatusBarColor(r, g, b, 0.9)
        else
            local rankColors = colorSettings.rankColors or {}
            if colorSettings.useRankColors and rankColors[i] then
                local rc = rankColors[i]
                bar.statusBar:SetStatusBarColor(rc.r, rc.g, rc.b, 1)
            else
                local bc = barSettings.barColor or {r=0.3, g=0.3, b=0.7, a=1}
                bar.statusBar:SetStatusBarColor(bc.r, bc.g, bc.b, bc.a or 1)
            end
        end

        -- Bar background (class tint / zebra / self-highlight)
        UI:ApplyBarBackground(bar, r, g, b, i, isLocal)

        -- Edge border
        if bar._edmUseClassBorder and bar._edmBorder then
            bar._edmBorder:SetBackdropBorderColor(r, g, b, 0.8)
        end

        -- === RANK ===
        if showRank then
            bar.rankText:SetText(bar._edmRankDot and "\226\151\143" or i)
        else
            bar.rankText:SetText("")
        end

        -- Top-rank gold accent (#1 performer)
        UI:ApplyTopRank(bar, i)

        -- === NAME ===
        -- the reference meter pattern: pass name directly to SetText.
        -- SecretValues and plain strings both work. Ambiguate for short names.
        local displayName = name
        -- Only the name's own secrecy decides this. Tying it to isSecret --
        -- which describes the damage values -- pushed every readable name
        -- through the fallback for the whole fight, losing the nickname
        -- lookup and the class colour along with it.
        if not (issecretvalue and issecretvalue(name)) then
            local plainName = tostring(name) or ""
            displayName = Utils.GetDisplayName(plainName, bar.plainGUID) or plainName or "Unknown"
            if displayName == "" then displayName = "Unknown" end
            if colorSettings.classColorText then
                displayName = string.format("|cff%02x%02x%02x", r*255, g*255, b*255) .. displayName .. "|r"
            end
        else
            -- A secret name is passed on, never read. With a readable GUID
            -- the plain name comes back instead (Forever), see
            -- Utils.RemoveRealmName.
            local short = Utils.RemoveRealmName(name, bar.plainGUID)
            if short then displayName = short end
        end
        bar.nameText:SetText(displayName)

        -- === VALUE TEXT ===
        -- the reference meter pattern: AbbreviateNumbers handles BOTH plain and secret values.
        -- string.format with %s handles ConditionalStrings natively on 12.0.
        -- For plain values: compute per-second ourselves from totalAmount / duration
        -- (API's amountPerSecond can return stale/wrong values on first tick of a new session)
        -- Same three independent parts as the other render path; see the note
        -- there for why there is no per-part tinting.
        -- The rate is shown for the damage/healing views and for the dedicated
        -- DPS/HPS views alike, so both render paths read the same way. It used
        -- to differ here: DPS mode printed a bare "12k/s" and no total.
        --
        -- Assembly goes through string.format ONLY. Abbr returns a
        -- ConditionalString for a SecretValue, and only string.format handles
        -- those — table.concat and `..` raise on them. Building this with
        -- table.concat is what silently killed the whole render in PvP: the
        -- error was swallowed by the pcall around this function and the window
        -- fell back to the (empty) database and showed "waiting for combat".
        -- One string per column; string.format stays the only assembly step,
        -- since Abbr returns a ConditionalString for SecretValues.
        local col = bar.cols or {}
        local function setCol(key, text) if col[key] then col[key]:SetText(text or "") end end

        local hasRate = isDamageDone or isHealingDone or isDPS
        setCol("total", (showValue and Abbr) and string.format("%s", Abbr(s.totalAmount)) or "")

        if showPerSecond and Abbr and hasRate then
            if not isSecret and duration and duration > 0 then
                local plainTotal = tonumber(tostring(s.totalAmount or 0)) or 0
                setCol("rate", string.format("%s", Abbr(plainTotal / duration)))
            else
                setCol("rate", string.format("%s", Abbr(s.amountPerSecond)))
            end
        else
            setCol("rate", "")
        end

        -- Percent needs two readable numbers. During a fight it has neither,
        -- and the tooltip says so rather than the column inventing something.
        if showPercent and not isSecret and percentBase > 0 then
            local plainVal = tonumber(tostring(s.totalAmount or 0)) or 0
            if isDPS and duration and duration > 0 then plainVal = plainVal / duration end
            setCol("pct", string.format("%.1f%%", (plainVal / percentBase) * 100))
        else
            setCol("pct", "")
        end

        -- === ICON ===
        -- Secret on Forever during a fight, whatever the documentation says: the
        -- comparison below raised and took the whole window with it. It can't be
        -- compared or cached then, but SetTexture accepts it.
        local rawSpecIcon = s.specIconID
        local specSecret = issecretvalue and issecretvalue(rawSpecIcon)
        local specIcon = (not specSecret) and rawSpecIcon or nil
        local safeClass = class or "UNKNOWN"
        -- Cache the spec icon by plain GUID so the DB / Overall / historical
        -- render path can reuse it instead of a generic class icon.
        if specIcon and specIcon > 0 then
            local cacheGuid = bar.plainGUID
            if not cacheGuid and s.sourceGUID and not (issecretvalue and issecretvalue(s.sourceGUID)) then
                cacheGuid = s.sourceGUID
            end
            if cacheGuid then UI._specIconCache[cacheGuid] = specIcon end
        end
        if bar._lastClass ~= safeClass or bar._lastSpecIcon ~= specIcon then
            bar._lastClass = safeClass
            bar._lastSpecIcon = specIcon
            if specIcon and specIcon > 0 then
                bar.icon:SetTexture(specIcon)
            else
                bar.icon:SetTexture(Utils.GetClassIcon(safeClass))
            end
        end
        if specSecret then
            -- Over the class icon just set; repainted once it is readable again.
            pcall(bar.icon.SetTexture, bar.icon, rawSpecIcon)
            bar._lastSpecIcon = "secret"
        end
        bar.icon:SetShown(showIcon)

        bar:Show()
    end

    -- One row at a time: a field this client answers differently costs that row
    -- its remaining columns, not the whole window. It is still recorded.
    for pos = 1, barCount do
        local rowOk, rowErr = pcall(renderRow, pos)
        if not rowOk then
            Utils.LogError("RENDER", "row:", tostring(rowErr))
            if self.bars[pos] then self.bars[pos]:Show() end
        end
    end
    self._rowsPaintedAt = GetTime()

    -- Hide unused bars
    for i = barCount + 1, #self.bars do
        if self.bars[i] then self.bars[i]:Hide() end
    end

    self.barCount = barCount
    self:ShowEmptyState(barCount == 0)
    self:LayoutBars()

    -- Status bar
    if self.statusBar then
        local showDuration = EDM.db and EDM.db.profile.display.showDuration ~= false
        if showDuration then
            self.statusBar.time:SetText(UI.CLOCK_ICON .. "  " .. Utils.FormatTime(duration))
        else
            self.statusBar.time:SetText("")
        end
        local showCurrentDPS = EDM.db and EDM.db.profile.display.showCurrentDPS ~= false
        if showCurrentDPS then
            if Abbr and sessionTotal then
                local label = "|cff8890a0" .. (L and L("Total:") or "Total:") .. "|r"
                if isDPS then
                    self.statusBar.total:SetText(string.format("%s %s/s", label, Abbr(sessionTotal)))
                else
                    self.statusBar.total:SetText(string.format("%s %s", label, Abbr(sessionTotal)))
                end
            else
                self.statusBar.total:SetText(sourceCount .. " players")
            end
        else
            self.statusBar.total:SetText("")
        end
    end

    -- ── Feed graph data ──
    if not isSecret then
        local isModeHeal = (self.mode == C.DISPLAY_MODE.HEALING_DONE or self.mode == C.DISPLAY_MODE.HPS)
        if isModeHeal then
            EDM.UI._graphHPS = total
        else
            EDM.UI._graphDPS = total
        end
    end
end

-- Apply settings to all instances
-- Deliberately resize every window and record it as the new per-instance
-- geometry. This is what the size sliders and the size presets call: without
-- it they would write profile.window.* and be immediately overruled by the
-- saved per-instance size that ApplySettings now prefers.
function UI:SetAllWindowSize(width, height)
    if not EDM.db then return end
    local profile = EDM.db.profile
    if profile and profile.window then
        profile.window.width = width
        profile.window.height = height
    end
    for _, instance in pairs(self.instances or {}) do
        if instance.frame then
            instance.frame:SetWidth(width)
            instance.frame:SetHeight(height)
            -- Write through both stores SavePosition uses, so the new size
            -- survives a reload and a profile switch alike.
            instance._userPlaced = true
            if instance.SavePosition then instance:SavePosition() end
            if instance.UpdateLayout then instance:UpdateLayout() end
        end
    end
end

-- Re-evaluate click-through for every window. Called on combat start and
-- end (Core:UpdateVisibility), so "Click Through Combat" follows the fight.
function UI:ApplyClickThrough(inCombat)
    local wdb = EDM.db and EDM.db.profile and EDM.db.profile.window or {}
    if inCombat == nil then inCombat = EDM.Core and EDM.Core.inCombat end
    local ct = wdb.clickThrough or (wdb.clickThroughInCombat and inCombat) or false
    for _, inst in pairs(self.instances or {}) do
        if inst.frame then inst.frame:EnableMouse(not ct) end
    end
end
function UI:ApplySettings()
    -- Initialize skins if needed
    if Skins and Skins.Initialize then
        Skins:Initialize()
    end

    local profile = EDM.db and EDM.db.profile or {}
    local skin = Skins and Skins:Get() or nil
    local skinBar = skin and skin.bar or {}
    local db = profile.bars or {}
    local wdb = profile.window or {}
    local tbdb = profile.titleBar or {}
    local sbdb = profile.statusBar or {}
    local cdb = profile.colors or {}
    local TPATH = "Interface\\AddOns\\EpicDamageMeter\\Textures\\"

    -- Resolve bar texture: user setting > skin > default
    local barTextureName = db.texture or skinBar.texture or "EDM Modern"
    local barTexture = LSM:Fetch("statusbar", barTextureName) or "Interface\\TargetingFrame\\UI-StatusBar"

    -- Resolve bar font via LibSharedMedia (supports all registered fonts)
    local barFontPath = LSM:Fetch("font", db.font or C.DEFAULT_FONT_NAME) or skinBar.font or LocaleFallbackFont()
    local barFontSize = db.fontSize or skinBar.fontSize or 11
    local valueFontSize = db.valueFontSize or (barFontSize - 1)
    local fontFlags = db.fontFlags or skinBar.fontFlags or "OUTLINE"
    local barHeight = db.height or skinBar.height or 18

    -- Validate font path: test SetFont on a hidden FontString to catch silently-broken fonts
    -- (Some font paths resolve without error but produce invisible text — e.g. removed WoW fonts)
    if not self._fontTestFS then
        self._fontTestFS = UIParent:CreateFontString(nil, "BACKGROUND")
        self._fontTestFS:SetPoint("TOP", UIParent, "BOTTOM", 0, -100) -- off-screen
    end
    local fontValid = pcall(self._fontTestFS.SetFont, self._fontTestFS, barFontPath, 12, "")
    if fontValid then
        -- Render test: SetFont can succeed but produce zero-width glyphs for broken fonts
        self._fontTestFS:SetText("ABCabc123")
        local w = self._fontTestFS:GetStringWidth()
        if not w or w < 1 then fontValid = false end
        self._fontTestFS:SetText("")
    end
    if not fontValid then
        barFontPath = DEFAULT_FONT_PATH
    end

    -- Update global font cache (used by GetBarFromPool for every bar activation)
    self._fontCache = {
        path = barFontPath,
        size = barFontSize,
        valueSize = valueFontSize,
        flags = fontFlags,
    }

    -- Resolve bar colors from user settings
    local nameColor = db.nameTextColor or {r=1, g=1, b=1, a=1}
    local valueColor = db.valueTextColor or {r=0.90, g=0.92, b=0.95, a=1}
    local barBgColor = db.barBackgroundColor or skinBar.backgroundColor or {r=0.03, g=0.03, b=0.04, a=0.90}
    local showBarBg = db.showBarBackground ~= false
    local showBarBorder = db.showBarBorder or false
    local barBorderColor = db.barBorderColor or {r=0.15, g=0.15, b=0.20, a=0.6}
    local barBorderSize = db.barBorderThickness or 1
    local useTextShadow = db.textShadow ~= false
    local useGlowOnHover = db.glowOnHover ~= false
    local barFillAlpha = db.barFillAlpha or 0.85
    local useClassColorBorder = db.useClassColorBorder or false

    -- ── Per-skin layout properties ──
    local fxdb = profile.effects or {}
    local iconShape = fxdb.iconShape or "square"
    -- NOTE: skins still carry a `valuePosition` ("right" / "overlay"), but the
    -- two only ever differed by how much room the name reserved — the value
    -- itself sat at the same right edge either way. Dynamic name/value
    -- anchoring below makes that split automatic, so the property no longer
    -- changes anything and is intentionally not read here.
    local rankStyle = fxdb.rankStyle or "number"
    local bgStyle = fxdb.bgStyle or "gradient"
    local bgDir = fxdb.bgDirection or "VERTICAL"

    -- ── Update bar pool ──
    for _, bar in ipairs(self.barPool) do
        -- Texture & size
        bar.statusBar:SetStatusBarTexture(barTexture)
        bar.statusBar:SetAlpha(barFillAlpha)
        bar:SetHeight(barHeight)

        -- Store Edge Display settings on bar for update loops
        bar._edmUseClassBorder = useClassColorBorder
        bar._edmBarFillAlpha = barFillAlpha

        -- ── Icon shape + visibility (per-skin) ──────────────
        local iconSz = db.iconSize or 0
        if iconSz <= 0 then iconSz = barHeight - 2 end
        if iconSz < 1 then iconSz = 1 end

        -- Turning "Show Icon" off has to reclaim the space, not leave a hole.
        -- A hidden texture still occupies its width, and both the rank and
        -- the name anchor off the icon's right edge, so the row stayed
        -- indented by the full icon width with nothing in it. Collapsing to a
        -- point is what the "none" shape already did; the switch must match.
        local iconOn = (iconShape ~= "none" and db.showIcon ~= false)
        if not iconOn then
            bar.icon:Hide()
            bar.icon:SetSize(1, 1)
            -- The round shape's ring is a separate texture that does not
            -- follow the icon. Switching to "none", or hiding the icon while
            -- the round shape was active, left the ring floating on its own.
            if bar._edmIconRing then bar._edmIconRing:Hide() end
        else
            bar.icon:SetSize(iconSz, iconSz)
            bar.icon:Show()
            if iconShape == "round" then
                -- Circular crop via texcoord
                bar.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                -- Round mask border
                if not bar._edmIconRing then
                    bar._edmIconRing = bar.textOverlay:CreateTexture(nil, "OVERLAY", nil, 2)
                    bar._edmIconRing:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
                end
                bar._edmIconRing:SetSize(iconSz + 6, iconSz + 6)
                bar._edmIconRing:SetPoint("CENTER", bar.icon, "CENTER", 2, -2)
                bar._edmIconRing:SetAlpha(0.6)
                bar._edmIconRing:Show()
            else
                -- Square icon (slight inset)
                bar.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
                if bar._edmIconRing then bar._edmIconRing:Hide() end
            end
        end

        -- ── Rank style (per-skin) ───────────────────────────
        local showRank = db.showRank ~= false
        if rankStyle == "none" then
            bar.rankText:Hide()
            bar.rankText:SetWidth(0)
        elseif rankStyle == "dot" then
            -- Colored dot instead of number — set in update loop via _edmRankDot flag
            bar.rankText:SetShown(showRank)
            bar.rankText:SetWidth(10)
            bar._edmRankDot = true
        else
            -- Standard number rank
            bar.rankText:SetShown(showRank)
            bar.rankText:SetWidth(14)
            bar._edmRankDot = false
        end

        -- ── Text anchoring based on layout ──────────────────
        -- Clear existing anchors to reposition
        bar.nameText:ClearAllPoints()
        bar.valueText:ClearAllPoints()
        bar.rankText:ClearAllPoints()
        bar.icon:ClearAllPoints()

        -- Icon position (always left)
        -- Same condition as the sizing above, reused rather than repeated so
        -- the two cannot drift apart.
        local iconVisible = iconOn
        bar.icon:SetPoint("LEFT", bar, "LEFT", 1, 0)

        -- Rank position (after icon) — always anchor even when hidden
        local hasRank = (rankStyle ~= "none" and showRank)
        bar.rankText:SetPoint("LEFT", bar.icon, "RIGHT", iconVisible and 3 or 0, 0)
        if hasRank then
            bar.rankText:SetJustifyH("CENTER")
        end

        -- Determine the left anchor for name text
        local nameAnchor = hasRank and bar.rankText or bar.icon
        local nameAnchorPad = hasRank and 3 or (iconVisible and 3 or 2)

        -- Value is anchored first so the name can yield to whatever width it
        -- actually needs. The old fixed reserves (-50 / -72) were guesses that
        -- a full row like "350.3K  8.8K DPS  28.9%" blows straight past, and
        -- the value then grew leftward across the name. Anchoring the name's
        -- right edge to the value's left edge makes the split exact, and hands
        -- the name the whole row whenever the value is empty or hidden.
        -- Columns are laid out first, then the name is told to stop at the
        -- leftmost one. Fixed widths mean nothing can grow into a neighbour,
        -- which the single concatenated value string could and did.
        local leftmostCol = UI:LayoutBarColumns(bar, barFontPath, valueFontSize, fontFlags)
        bar.nameText:SetPoint("LEFT", nameAnchor, "RIGHT", nameAnchorPad, 0)
        if leftmostCol then
            bar.nameText:SetPoint("RIGHT", leftmostCol, "LEFT", -6, 0)
        else
            bar.nameText:SetPoint("RIGHT", bar, "RIGHT", -5, 0)
        end
        bar.nameText:SetJustifyH("LEFT")

        -- ── Fonts ───────────────────────────────────────────
        local rankFontSize = (rankStyle == "dot") and (barFontSize - 1) or (barFontSize - 2)
        SafeSetFont(bar.nameText,  barFontPath, barFontSize,  fontFlags)
        SafeSetFont(bar.valueText, barFontPath, valueFontSize, fontFlags)
        -- Columns share the value font and colour.
        if bar.cols then
            for _, fs in pairs(bar.cols) do
                SafeSetFont(fs, barFontPath, valueFontSize, fontFlags)
                fs:SetTextColor(valueColor.r, valueColor.g, valueColor.b, valueColor.a or 1)
            end
        end
        SafeSetFont(bar.rankText,  barFontPath, rankFontSize,  fontFlags)

        -- Text colors
        bar.nameText:SetTextColor(nameColor.r, nameColor.g, nameColor.b, nameColor.a or 1)
        bar.valueText:SetTextColor(valueColor.r, valueColor.g, valueColor.b, valueColor.a or 1)
        bar.rankText:SetTextColor(valueColor.r * 0.8, valueColor.g * 0.8, valueColor.b * 0.8, valueColor.a or 1)

        -- Text shadow
        if useTextShadow then
            bar.nameText:SetShadowColor(0, 0, 0, 0.8); bar.nameText:SetShadowOffset(1, -1)
            bar.valueText:SetShadowColor(0, 0, 0, 0.8); bar.valueText:SetShadowOffset(1, -1)
        else
            bar.nameText:SetShadowColor(0, 0, 0, 0); bar.nameText:SetShadowOffset(0, 0)
            bar.valueText:SetShadowColor(0, 0, 0, 0); bar.valueText:SetShadowOffset(0, 0)
        end

        -- ── Bar background (per-skin style) ─────────────────
        if showBarBg then
            bar.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
            local a = barBgColor.a or 0.92
            if bgStyle == "solid" then
                -- Flat solid color, no gradient
                EDM_SG(bar.bg, "VERTICAL", barBgColor.r, barBgColor.g, barBgColor.b, a, barBgColor.r, barBgColor.g, barBgColor.b, a)
            elseif bgStyle == "dark" then
                -- Extra dark with subtle directional gradient
                EDM_SG(bar.bg, bgDir, barBgColor.r * 0.5, barBgColor.g * 0.5, barBgColor.b * 0.5, a, barBgColor.r * 0.8, barBgColor.g * 0.8, barBgColor.b * 0.8, a)
            elseif bgStyle == "none" then
                bar.bg:Hide()
            else
                -- Standard gradient (lighter top, darker bottom or L-to-R)
                EDM_SG(bar.bg, bgDir, barBgColor.r * 1.2, barBgColor.g * 1.2, barBgColor.b * 1.2, a, barBgColor.r * 0.7, barBgColor.g * 0.7, barBgColor.b * 0.7, a)
            end
            if bgStyle ~= "none" then bar.bg:Show() end
        else
            bar.bg:Hide()
        end

        -- Bar border (4 edge textures — avoids BackdropTemplate layout side-effects)
        if showBarBorder then
            if not bar._edmBorderEdges then
                local lvl = bar:GetFrameLevel() + 3
                local f = CreateFrame("Frame", nil, bar)
                f:SetAllPoints(bar)
                f:SetFrameLevel(lvl)
                local t = f:CreateTexture(nil, "OVERLAY"); t:SetHeight(barBorderSize); t:SetPoint("TOPLEFT"); t:SetPoint("TOPRIGHT"); f._top = t
                local b2 = f:CreateTexture(nil, "OVERLAY"); b2:SetHeight(barBorderSize); b2:SetPoint("BOTTOMLEFT"); b2:SetPoint("BOTTOMRIGHT"); f._bottom = b2
                local l = f:CreateTexture(nil, "OVERLAY"); l:SetWidth(barBorderSize); l:SetPoint("TOPLEFT"); l:SetPoint("BOTTOMLEFT"); f._left = l
                local r = f:CreateTexture(nil, "OVERLAY"); r:SetWidth(barBorderSize); r:SetPoint("TOPRIGHT"); r:SetPoint("BOTTOMRIGHT"); f._right = r
                bar._edmBorderEdges = f
            end
            local bc = barBorderColor
            local a = bc.a or 0.6
            for _, edge in ipairs({"_top", "_bottom", "_left", "_right"}) do
                local tex = bar._edmBorderEdges[edge]
                tex:SetColorTexture(bc.r, bc.g, bc.b, a)
                if edge == "_top" or edge == "_bottom" then tex:SetHeight(barBorderSize) else tex:SetWidth(barBorderSize) end
            end
            bar._edmBorderEdges:Show()
        elseif bar._edmBorderEdges then
            bar._edmBorderEdges:Hide()
        end

        -- Highlight from skin
        if bar.highlight then
            local gc = skinBar.glowColor
            if gc then
                bar.highlight:SetTexture(TPATH .. "highlight_bar")
                bar.highlight:SetVertexColor(gc.r, gc.g, gc.b, (gc.a or 0.15) * 3)
            end
        end

        -- Glow-on-hover: user setting overrides skin
        bar._edmGlowOnHover = useGlowOnHover and (skinBar.glowOnHover ~= false)

        -- ── Bar overlay — per-skin effect types ──────────────────
        local fxdb = profile.effects or {}
        local overlayType = fxdb.overlay or db.barOverlay or "glossy"
        local oc = fxdb.overlayColor
        if not bar._edmOverlay then
            bar._edmOverlay = bar:CreateTexture(nil, "ARTWORK", nil, 2)
            bar._edmOverlay:SetAllPoints(bar)
        end
        -- Second overlay layer for compound effects
        if not bar._edmOverlay2 then
            bar._edmOverlay2 = bar:CreateTexture(nil, "ARTWORK", nil, 3)
            bar._edmOverlay2:SetAllPoints(bar)
            bar._edmOverlay2:Hide()
        end

        if overlayType == "glossy" then
            bar._edmOverlay:SetTexture(TPATH .. "overlay_gloss")
            if oc then bar._edmOverlay:SetVertexColor(oc.r, oc.g, oc.b, 1) end
            bar._edmOverlay:SetAlpha(oc and oc.a or 0.20)
            bar._edmOverlay:SetBlendMode("ADD")
            bar._edmOverlay:Show()
            bar._edmOverlay2:Hide()
        elseif overlayType == "shadow" then
            bar._edmOverlay:SetTexture(TPATH .. "overlay_shadow")
            bar._edmOverlay:SetAlpha(0.30)
            bar._edmOverlay:SetBlendMode("BLEND")
            bar._edmOverlay:Show()
            bar._edmOverlay2:Hide()
        elseif overlayType == "gradient" then
            bar._edmOverlay:SetTexture("Interface\\Buttons\\WHITE8X8")
            EDM_SG(bar._edmOverlay, "VERTICAL", 0, 0, 0, 0.3, 1, 1, 1, 0.08)
            bar._edmOverlay:SetBlendMode("BLEND")
            bar._edmOverlay:Show()
            bar._edmOverlay2:Hide()
        elseif overlayType == "topShine" then
            -- Bright line at top fading downward (clean, modern)
            local c = oc or { r = 1, g = 1, b = 1, a = 0.08 }
            bar._edmOverlay:SetTexture("Interface\\Buttons\\WHITE8X8")
            bar._edmOverlay:ClearAllPoints()
            bar._edmOverlay:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
            bar._edmOverlay:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
            bar._edmOverlay:SetHeight(math.max(4, math.floor(barHeight * 0.5)))
            EDM_SG(bar._edmOverlay, "VERTICAL", c.r, c.g, c.b, 0, c.r, c.g, c.b, c.a)
            bar._edmOverlay:SetBlendMode("ADD")
            bar._edmOverlay:Show()
            bar._edmOverlay2:Hide()
        elseif overlayType == "bottomFade" then
            -- Warm glow from bottom (fire/blood skins)
            local c = oc or { r = 1, g = 0.4, b = 0.05, a = 0.12 }
            bar._edmOverlay:SetTexture("Interface\\Buttons\\WHITE8X8")
            bar._edmOverlay:ClearAllPoints()
            bar._edmOverlay:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
            bar._edmOverlay:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
            bar._edmOverlay:SetHeight(math.max(4, math.floor(barHeight * 0.6)))
            EDM_SG(bar._edmOverlay, "VERTICAL", c.r, c.g, c.b, c.a, c.r, c.g, c.b, 0)
            bar._edmOverlay:SetBlendMode("ADD")
            bar._edmOverlay:Show()
            bar._edmOverlay2:Hide()
        elseif overlayType == "innerGlow" then
            -- Glow from BOTH top and bottom edges inward (neon/cyberpunk)
            local c = oc or { r = 0, g = 0.9, b = 1, a = 0.12 }
            local glowH = math.max(4, math.floor(barHeight * 0.4))
            bar._edmOverlay:SetTexture("Interface\\Buttons\\WHITE8X8")
            bar._edmOverlay:ClearAllPoints()
            bar._edmOverlay:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
            bar._edmOverlay:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
            bar._edmOverlay:SetHeight(glowH)
            EDM_SG(bar._edmOverlay, "VERTICAL", c.r, c.g, c.b, 0, c.r, c.g, c.b, c.a)
            bar._edmOverlay:SetBlendMode("ADD")
            bar._edmOverlay:Show()
            -- Second layer for bottom glow
            bar._edmOverlay2:SetTexture("Interface\\Buttons\\WHITE8X8")
            bar._edmOverlay2:ClearAllPoints()
            bar._edmOverlay2:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
            bar._edmOverlay2:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
            bar._edmOverlay2:SetHeight(glowH)
            EDM_SG(bar._edmOverlay2, "VERTICAL", c.r, c.g, c.b, c.a * 0.7, c.r, c.g, c.b, 0)
            bar._edmOverlay2:SetBlendMode("ADD")
            bar._edmOverlay2:Show()
        elseif overlayType == "duoTone" then
            -- Horizontal two-color gradient (ocean/nature)
            local c1 = oc or { r = 0.1, g = 0.5, b = 0.6, a = 0.08 }
            local c2 = fxdb.overlayColor2 or { r = 0.0, g = 0.3, b = 0.5, a = 0.06 }
            bar._edmOverlay:SetTexture("Interface\\Buttons\\WHITE8X8")
            bar._edmOverlay:ClearAllPoints()
            bar._edmOverlay:SetAllPoints(bar)
            EDM_SG(bar._edmOverlay, "HORIZONTAL", c1.r, c1.g, c1.b, c1.a, c2.r, c2.g, c2.b, c2.a)
            bar._edmOverlay:SetBlendMode("ADD")
            bar._edmOverlay:Show()
            bar._edmOverlay2:Hide()
        elseif overlayType == "scanline" then
            -- Horizontal scanline effect (hacker/toxic)
            local c = oc or { r = 0, g = 0.8, b = 0.1, a = 0.06 }
            bar._edmOverlay:SetTexture("Interface\\Buttons\\WHITE8X8")
            bar._edmOverlay:ClearAllPoints()
            bar._edmOverlay:SetAllPoints(bar)
            EDM_SG(bar._edmOverlay, "VERTICAL", c.r, c.g, c.b, c.a * 0.3, c.r, c.g, c.b, c.a)
            bar._edmOverlay:SetBlendMode("ADD")
            -- Create repeating horizontal lines via multiple thin strips
            bar._edmOverlay:Show()
            -- Second layer: dark horizontal stripe for scanline feel
            bar._edmOverlay2:SetTexture("Interface\\Buttons\\WHITE8X8")
            bar._edmOverlay2:ClearAllPoints()
            bar._edmOverlay2:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
            bar._edmOverlay2:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
            bar._edmOverlay2:SetHeight(1)
            bar._edmOverlay2:SetColorTexture(0, 0, 0, 0.15)
            bar._edmOverlay2:SetBlendMode("BLEND")
            bar._edmOverlay2:Show()
        elseif overlayType == "holographic" then
            -- Iridescent shifting left-to-right gradient (holo)
            local c1 = oc or { r = 0.5, g = 0.7, b = 1.0, a = 0.08 }
            local c2 = fxdb.overlayColor2 or { r = 1.0, g = 0.5, b = 0.7, a = 0.06 }
            bar._edmOverlay:SetTexture("Interface\\Buttons\\WHITE8X8")
            bar._edmOverlay:ClearAllPoints()
            bar._edmOverlay:SetAllPoints(bar)
            EDM_SG(bar._edmOverlay, "HORIZONTAL", c1.r, c1.g, c1.b, c1.a, c2.r, c2.g, c2.b, c2.a)
            bar._edmOverlay:SetBlendMode("ADD")
            bar._edmOverlay:Show()
            -- Top shine for holographic depth
            bar._edmOverlay2:SetTexture("Interface\\Buttons\\WHITE8X8")
            bar._edmOverlay2:ClearAllPoints()
            bar._edmOverlay2:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
            bar._edmOverlay2:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
            bar._edmOverlay2:SetHeight(math.max(3, math.floor(barHeight * 0.35)))
            EDM_SG(bar._edmOverlay2, "VERTICAL", 1, 1, 1, 0, 1, 1, 1, 0.06)
            bar._edmOverlay2:SetBlendMode("ADD")
            bar._edmOverlay2:Show()
        else
            -- "none"
            bar._edmOverlay:ClearAllPoints()
            bar._edmOverlay:SetAllPoints(bar)
            bar._edmOverlay:Hide()
            bar._edmOverlay2:Hide()
        end

        -- Skin-applied bar decorations (accents, glow strips, spark color, etc.)
        if Skins and Skins.ApplyBar then
            Skins:ApplyBar(bar.statusBar, bar.nameText, bar.valueText)
        end
    end

    -- ── Apply settings to all window instances ──
    for _, instance in pairs(self.instances) do
        -- Window backdrop: skin base, then user overrides
        local skinWin = skin and skin.window or {}
        local edgeFile = skinWin.border
        local edgeSize = wdb.borderThickness or skinWin.borderSize or 1
        if wdb.showBorder == false or skinWin.borderStyle == "none" then
            edgeFile = nil; edgeSize = 0
        end

        instance.frame:SetBackdrop({
            bgFile = skinWin.background or "Interface\\Buttons\\WHITE8X8",
            edgeFile = edgeFile,
            edgeSize = edgeSize,
            insets = { left = skinWin.inset or 1, right = skinWin.inset or 1, top = skinWin.inset or 1, bottom = skinWin.inset or 1 }
        })

        -- Background color: user > skin
        if not wdb.showBackground then
            instance.frame:SetBackdropColor(0, 0, 0, 0)
        else
            local bg = wdb.backgroundColor or skinWin.backgroundColor or {r=0.05,g=0.05,b=0.05,a=0.85}
            instance.frame:SetBackdropColor(bg.r, bg.g, bg.b, bg.a or 0.85)
        end

        -- Border color: user > skin
        if edgeFile then
            local bc = wdb.borderColor or skinWin.borderColor or {r=0.3,g=0.3,b=0.3,a=1}
            instance.frame:SetBackdropBorderColor(bc.r, bc.g, bc.b, bc.a or 1)
        end

        -- Size: a window the user dragged to size keeps that size.
        --
        -- ApplySettings runs on EVERY option change and again at login, and it
        -- used to force profile.window.width/height onto every window. Dragging
        -- the resize grip saves per instance (SavePosition), so the next option
        -- you touched — any option — snapped the window back to the shared
        -- value, and so did logging in. Locking never helped: `locked` only
        -- gates StartSizing, it has no say in what happens here.
        --
        -- The size sliders still win when actually used: they push their value
        -- into the per-instance geometry via UI:SetAllWindowSize.
        local savedGeom = (EDM.db.char and EDM.db.char.windows and EDM.db.char.windows[instance.id])
            or (profile._windows and profile._windows[instance.id])
        instance.frame:SetWidth((savedGeom and savedGeom.width) or wdb.width or 300)
        instance.frame:SetHeight((savedGeom and savedGeom.height) or wdb.height or 200)
        instance.frame:SetScale(wdb.scale or 1.0)
        instance.frame:SetAlpha(wdb.opacity or 0.9)

        -- ── Title Bar ──
        if instance.titleBar then
            local showTitle = tbdb.show ~= false
            instance.titleBar:SetShown(showTitle)

            -- Hiding the title bar has to give its space back. The toolbar
            -- hangs off the title bar's bottom edge, and a hidden frame keeps
            -- its place, so the strip stayed behind as an empty band above
            -- the toolbar. Without a title bar the toolbar starts at the top
            -- of the window (a few pixels lower on the rounded glass, so it
            -- clears the corner curve).
            if instance.toolbar then
                instance.toolbar:ClearAllPoints()
                if showTitle then
                    instance.toolbar:SetPoint("TOPLEFT", instance.titleBar, "BOTTOMLEFT", 0, 0)
                    instance.toolbar:SetPoint("TOPRIGHT", instance.titleBar, "BOTTOMRIGHT", 0, 0)
                else
                    local gap = (EDM.Nova and EDM.Nova.IsActive and EDM.Nova:IsActive()) and 4 or 0
                    instance.toolbar:SetPoint("TOPLEFT", instance.frame, "TOPLEFT", 0, -gap)
                    instance.toolbar:SetPoint("TOPRIGHT", instance.frame, "TOPRIGHT", 0, -gap)
                end
            end

            if showTitle then
                local skinTB = skin and skin.titleBar or {}
                local tbHeight = tbdb.height or skinTB.height or 24
                instance.titleBar:SetHeight(tbHeight)

                -- Title bar color: user > skin gradient > skin solid
                local tbColor = tbdb.color or skinTB.backgroundColor
                if skinTB.gradientStart and skinTB.gradientEnd and not tbdb.color then
                    instance.titleBar.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
                    EDM_SG(instance.titleBar.bg, "VERTICAL", skinTB.gradientStart.r, skinTB.gradientStart.g, skinTB.gradientStart.b, skinTB.gradientStart.a or 1, skinTB.gradientEnd.r, skinTB.gradientEnd.g, skinTB.gradientEnd.b, skinTB.gradientEnd.a or 1)
                elseif tbColor then
                    instance.titleBar.bg:SetColorTexture(tbColor.r, tbColor.g, tbColor.b, tbColor.a or 0.98)
                end

                -- Title font
                local tbFontPath = LSM:Fetch("font", tbdb.font or C.DEFAULT_FONT_NAME) or skinTB.font or LocaleFallbackFont()
                local tbFontSize = tbdb.fontSize or skinTB.fontSize or 10
                SafeSetFont(instance.titleText, tbFontPath, tbFontSize, skinTB.fontFlags or "OUTLINE")
                local tfc = tbdb.fontColor or skinTB.fontColor or {r=0.80,g=0.82,b=0.88,a=1}
                instance.titleText:SetTextColor(tfc.r, tfc.g, tfc.b, tfc.a or 1)

                -- Accent line (gradient glow)
                if instance.titleBar.topAccent then
                    local showAccent = tbdb.showAccentLine ~= false
                    if showAccent then
                        local ac = tbdb.accentColor or (skinTB.accentColor) or {r=0.35,g=0.55,b=1.0,a=0.6}
                        local ah = skinTB.accentHeight or 2
                        instance.titleBar.topAccent:SetHeight(ah)
                        instance.titleBar.topAccent:SetTexture("Interface\\Buttons\\WHITE8X8")
                        EDM_SG(instance.titleBar.topAccent, "HORIZONTAL", ac.r * 0.6, ac.g * 0.8, ac.b, ac.a or 0.6, ac.r * 1.4, ac.g * 0.5, ac.b, (ac.a or 0.6) * 0.5)
                        instance.titleBar.topAccent:Show()
                        -- Glow beneath accent
                        if instance.titleBar.accentGlow then
                            instance.titleBar.accentGlow:Show()
                        end
                    else
                        instance.titleBar.topAccent:Hide()
                        if instance.titleBar.accentGlow then
                            instance.titleBar.accentGlow:Hide()
                        end
                    end
                end

                -- Button sizing
                local btnSize = tbdb.buttonSize or 16
                local btnSpacing = tbdb.buttonSpacing or 2
                if instance.titleBar.buttons then
                    -- Which buttons are shown: one switch per button, as in
                    -- the reference. Applied first, because the layout below
                    -- only places buttons that are shown, so the rest close up.
                    local keys = instance.titleBar.buttonKeys
                    local shownSetting = tbdb.shownButtons
                    for i, btn in ipairs(instance.titleBar.buttons) do
                        local key = keys and keys[i]
                        btn:SetShown(not (shownSetting and key and shownSetting[key] == false))
                    end

                    local xOff = -4
                    for i = #instance.titleBar.buttons, 1, -1 do
                        local btn = instance.titleBar.buttons[i]
                        if btn and btn:IsShown() then
                            btn:SetSize(btnSize, btnSize)
                            btn:ClearAllPoints()
                            btn:SetPoint("RIGHT", instance.titleBar, "RIGHT", xOff, 0)
                            xOff = xOff - btnSize - btnSpacing
                        end
                    end
                end
            end
        end

        -- ── Toolbar ──
        if instance.toolbar then
            local skinWinBg = skinWin.backgroundColor or {r=0.06,g=0.06,b=0.09,a=0.94}
            instance.toolbar.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
            EDM_SG(instance.toolbar.bg, "VERTICAL", skinWinBg.r * 1.3, skinWinBg.g * 1.3, skinWinBg.b * 1.3, 0.94, skinWinBg.r * 0.8, skinWinBg.g * 0.8, skinWinBg.b * 0.8, 0.94)
        end

        -- ── Status Bar ──
        if instance.statusBar then
            local showSB = sbdb.show ~= false
            instance.statusBar:SetShown(showSB)

            if showSB then
                local sbHeight = sbdb.height or 16
                instance.statusBar:SetHeight(sbHeight)

                -- Status bar background color
                local sbc = sbdb.color or {r=0.05,g=0.05,b=0.07,a=0.92}
                instance.statusBar.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
                EDM_SG(instance.statusBar.bg, "HORIZONTAL", sbc.r * 1.1, sbc.g * 1.1, sbc.b * 1.1, sbc.a or 0.92, sbc.r, sbc.g, sbc.b, sbc.a or 0.92)

                -- Status bar font
                local sbFontPath = LSM:Fetch("font", sbdb.font or C.DEFAULT_FONT_NAME) or LocaleFallbackFont()
                local sbFontSz = sbdb.fontSize or 8
                local sbFontColor = sbdb.fontColor or {r=0.50,g=0.55,b=0.65,a=1}
                if instance.statusBar.info then
                    SafeSetFont(instance.statusBar.info, sbFontPath, sbFontSz, "OUTLINE")
                    instance.statusBar.info:SetTextColor(sbFontColor.r, sbFontColor.g, sbFontColor.b, sbFontColor.a or 1)
                end
                if instance.statusBar.time then
                    SafeSetFont(instance.statusBar.time, sbFontPath, sbFontSz, "OUTLINE")
                    instance.statusBar.time:SetTextColor(sbFontColor.r, sbFontColor.g, sbFontColor.b, sbFontColor.a or 1)
                end
                if instance.statusBar.total then
                    SafeSetFont(instance.statusBar.total, sbFontPath, sbFontSz, "OUTLINE")
                    instance.statusBar.total:SetTextColor(sbFontColor.r, sbFontColor.g, sbFontColor.b, sbFontColor.a or 1)
                end
            end
        end

        -- ── Click Through ──
        -- "Click Through Combat" was saved and never read; it counts here.
        local ct = wdb.clickThrough or (wdb.clickThroughInCombat and EDM.Core and EDM.Core.inCombat) or false
        instance.frame:EnableMouse(not ct)

        instance:UpdateLayout()
        instance:InvalidateBarCache()
    end

    -- Force immediate bar re-render so changes are visible instantly (don't wait for 0.5s timer)
    self:UpdateAll()
end

-- Set locked state for all instances
function UI:SetLocked(locked)
    for _, instance in pairs(self.instances) do
        if locked then
            instance.frame:SetMovable(false)
            if instance.resizeHandle then
                instance.resizeHandle:Hide()
            end
        else
            instance.frame:SetMovable(true)
            if instance.resizeHandle then
                instance.resizeHandle:Show()
            end
        end
    end
end

-- Toggle visibility
function UI:Toggle()
    for _, instance in pairs(self.instances) do
        if instance.frame:IsShown() then
            instance.frame:Hide()
        else
            instance.frame:Show()
            instance:UpdateBars()
        end
    end
end

-- Legacy compatibility
function UI:UpdateBars()
    self:UpdateAll()
end
