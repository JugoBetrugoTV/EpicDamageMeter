--[[
    EpicDamageMeter - Tools
    The small windows that sit beside the meter: group check, spell compare,
    tank watch, boss report, fight archive, threat strip.

    This file is the shared part: a registry (so the settings tab and the slash
    command know what exists), a window factory (position remembered, Epic /
    glass look applied, the addon's font), and a few unit helpers. Each tool
    lives in its own file and registers itself here.
]]

local ADDON_NAME, EDM = ...

local Tools = { list = {}, byId = {} }
EDM.Tools = Tools

local Utils = EDM.Utils
local C = EDM.Constants

local WHITE8 = "Interface\\Buttons\\WHITE8X8"

local function L(key)
    local t = _G.EpicDamageMeter_Locale
    return (t and t[key]) or key
end
Tools.L = L

-- ── Settings ────────────────────────────────────────────────────────────────

-- profile.tools.<id>, with defaults filled in once. Reads before the database
-- exists (very early events) get a throwaway copy of the defaults.
function Tools.Section(id, defaults)
    local p = EDM.db and EDM.db.profile
    if not p then
        local t = {}
        for k, v in pairs(defaults or {}) do t[k] = v end
        return t
    end
    p.tools = p.tools or {}
    local s = p.tools[id]
    if not s then s = {}; p.tools[id] = s end
    for k, v in pairs(defaults or {}) do
        if s[k] == nil then s[k] = v end
    end
    return s
end

-- ── Registry ────────────────────────────────────────────────────────────────

-- def: id, name, desc (locale keys), slash = { "check", ... }, open = function(),
--      available = function() -> bool (default true), options = { { label, tip,
--      get, set }, ... }
function Tools:Register(def)
    if not def or not def.id or self.byId[def.id] then return end
    self.byId[def.id] = def
    self.list[#self.list + 1] = def
end

function Tools:IsAvailable(def)
    if not def.available then return true end
    local ok, yes = pcall(def.available)
    return ok and yes and true or false
end

function Tools:Open(id)
    local def = self.byId[id]
    if not def or not def.open then return end
    if not self:IsAvailable(def) then
        if EDM.Core and EDM.Core.Print then
            EDM.Core:Print(L("This tool is not available on this client."))
        end
        return
    end
    local ok, err = pcall(def.open)
    if not ok and Utils and Utils.LogError then
        Utils.LogError("UI", "Tools:Open(" .. tostring(id) .. "): " .. tostring(err))
    end
end

-- /edm <word> -- true when the word belonged to a tool.
function Tools:Handle(input)
    local word = (input or ""):match("^(%S+)")
    if not word then return false end
    word = word:lower()
    if word == "tools" then
        local cfg = EDM.Config
        if cfg and cfg.ShowQuickPanel then
            if not cfg.quickPanel or not cfg.quickPanel:IsShown() then cfg:ShowQuickPanel() end
            local idx = cfg.FindTabIndex and cfg:FindTabIndex("BuildToolsTab")
            if idx then cfg:SelectTab(idx) end
        end
        return true
    end
    for _, def in ipairs(self.list) do
        for _, s in ipairs(def.slash or {}) do
            if s == word then
                self:Open(def.id)
                return true
            end
        end
    end
    return false
end

-- ── Helpers ─────────────────────────────────────────────────────────────────

local TEX = "Interface\\AddOns\\EpicDamageMeter\\Textures\\"

-- A texture of the addon by file name (no extension).
function Tools.Tex(name) return TEX .. name end

-- The same as an inline picture for a text: |T...|t
function Tools.Inline(name, size)
    size = size or 12
    return string.format("|T%s:%d:%d|t", TEX .. name, size, size)
end

function Tools.SetFont(fs, size, flags)
    local path = EDM.GetLocaleFont and EDM.GetLocaleFont()
    if type(path) ~= "string" or path == "" then
        path = (C and C.DEFAULT_FONT_PATH) or STANDARD_TEXT_FONT
    end
    Utils.SafeSetFont(fs, path, size or 11, flags or "")
end

-- A readable value, or nil: a SecretValue is never inspected.
function Tools.Plain(v)
    if v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- The unit tokens of everyone in the group, yourself included.
function Tools.GroupUnits()
    local list = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do list[#list + 1] = "raid" .. i end
    elseif IsInGroup() then
        list[1] = "player"
        for i = 1, GetNumGroupMembers() - 1 do list[#list + 1] = "party" .. i end
    else
        list[1] = "player"
    end
    return list
end

-- The chat channel a group message goes to, or nil when alone.
function Tools.GroupChannel()
    if IsInGroup and LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
        return "INSTANCE_CHAT"
    end
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
    return nil
end

-- Low percent green, high percent red (the colour a threat or fill bar takes).
function Tools.PercentColor(pct)
    pct = math.max(0, math.min(100, pct or 0))
    return math.min(1, pct / 50), math.min(1, (100 - pct) / 50)
end

function Tools.ClassColor(class)
    if Utils and Utils.GetClassColor then
        local r, g, b = Utils.GetClassColor(class)
        if r then return r, g, b end
    end
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return 0.85, 0.85, 0.9
end

-- Role icon: a small circle from the game's own role sheet.
local ROLE_TEX = "Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES"
function Tools.SetRoleIcon(tex, role)
    if role and role ~= "NONE" and GetTexCoordsForRoleSmallCircle then
        local ok, l, r, t, b = pcall(GetTexCoordsForRoleSmallCircle, role)
        if ok and l then
            tex:SetTexture(ROLE_TEX)
            tex:SetTexCoord(l, r, t, b)
            tex:Show()
            return
        end
    end
    tex:Hide()
end

-- ── Window factory ──────────────────────────────────────────────────────────

-- A movable, closable window. Returns the frame; `f.body` is the area below the
-- title strip, `f.title` the title text. Its position is saved per tool.
function Tools:NewWindow(id, titleKey, width, height, icon)
    local name = "EDMTool" .. id
    local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    f:SetSize(width, height)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetBackdrop({
        bgFile = WHITE8, edgeFile = WHITE8, edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    f:SetBackdropColor(0.05, 0.05, 0.07, 0.97)
    f:SetBackdropBorderColor(0.24, 0.27, 0.37, 0.9)
    f:Hide()
    tinsert(UISpecialFrames, name)

    -- Where it was left.
    local saved = Tools.Section("pos", {})[id]
    f:ClearAllPoints()
    if type(saved) == "table" and saved.point then
        f:SetPoint(saved.point, UIParent, saved.rel or saved.point, saved.x or 0, saved.y or 0)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    end

    local bar = CreateFrame("Frame", nil, f)
    bar:SetHeight(26)
    bar:SetPoint("TOPLEFT", 1, -1)
    bar:SetPoint("TOPRIGHT", -1, -1)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function() f:StartMoving() end)
    bar:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local point, _, rel, x, y = f:GetPoint()
        Tools.Section("pos", {})[id] = { point = point, rel = rel, x = x, y = y }
    end)
    f.bar = bar

    local titleX = 10
    if icon then
        f.titleIcon = bar:CreateTexture(nil, "ARTWORK")
        f.titleIcon:SetSize(16, 16)
        f.titleIcon:SetPoint("LEFT", 8, 0)
        f.titleIcon:SetTexture(TEX .. icon)
        local g = C and C.BRAND and C.BRAND.gold
        if g then f.titleIcon:SetVertexColor(g.r, g.g, g.b, 1) end
        titleX = 30
    end
    f.title = bar:CreateFontString(nil, "OVERLAY")
    Tools.SetFont(f.title, 12, "OUTLINE")
    f.title:SetPoint("LEFT", titleX, 0)
    local br = C and C.BRAND
    if br then f.title:SetTextColor(br.gold.r, br.gold.g, br.gold.b, 1) end
    f.title:SetText(L(titleKey))

    local close = CreateFrame("Button", nil, bar)
    close:SetSize(20, 20)
    close:SetPoint("RIGHT", -4, 0)
    close.t = close:CreateFontString(nil, "OVERLAY")
    Tools.SetFont(close.t, 13, "OUTLINE")
    close.t:SetPoint("CENTER")
    close.t:SetText("x")
    close.t:SetTextColor(0.7, 0.7, 0.75, 1)
    close:SetScript("OnClick", function() f:Hide() end)
    close:SetScript("OnEnter", function(b) b.t:SetTextColor(1, 0.4, 0.4, 1) end)
    close:SetScript("OnLeave", function(b) b.t:SetTextColor(0.7, 0.7, 0.75, 1) end)
    f.close = close

    f.rule = bar:CreateTexture(nil, "ARTWORK")
    f.rule:SetHeight(1)
    f.rule:SetPoint("BOTTOMLEFT", 0, 0)
    f.rule:SetPoint("BOTTOMRIGHT", 0, 0)
    f.rule:SetColorTexture(1, 1, 1, 0.08)

    f.body = CreateFrame("Frame", nil, f)
    f.body:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, 0)
    f.body:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)

    -- The Epic / glass look, like the other windows.
    local nova = EDM.Nova
    if nova and nova.AddWindow then
        pcall(nova.AddWindow, nova, name)
        pcall(nova.GlassWindows, nova)
    end
    return f
end

-- A ribbon behind a title: the two ends and the stretching middle of
-- Textures/banner_<kind>. Its height is the cap width (the ends are square).
-- kind: victory | defeat | neutral | boss. Put the text on a font string made
-- from the banner itself, so it draws above the ribbon.
local BANNER_CAP = 48 / 256
function Tools.NewBanner(parent, kind, height)
    local b = CreateFrame("Frame", nil, parent)
    b:SetHeight(height)
    b.l = b:CreateTexture(nil, "BACKGROUND")
    b.m = b:CreateTexture(nil, "BACKGROUND")
    b.r = b:CreateTexture(nil, "BACKGROUND")
    b.l:SetPoint("TOPLEFT"); b.l:SetPoint("BOTTOMLEFT"); b.l:SetWidth(height)
    b.r:SetPoint("TOPRIGHT"); b.r:SetPoint("BOTTOMRIGHT"); b.r:SetWidth(height)
    b.m:SetPoint("TOPLEFT", b.l, "TOPRIGHT"); b.m:SetPoint("BOTTOMRIGHT", b.r, "BOTTOMLEFT")
    b.l:SetTexCoord(0, BANNER_CAP, 0, 1)
    b.m:SetTexCoord(BANNER_CAP, 1 - BANNER_CAP, 0, 1)
    b.r:SetTexCoord(1 - BANNER_CAP, 1, 0, 1)
    function b:SetKind(k)
        if self._kind == k then return end
        self._kind = k
        local file = TEX .. "banner_" .. k
        self.l:SetTexture(file); self.m:SetTexture(file); self.r:SetTexture(file)
    end
    b:SetKind(kind or "neutral")
    return b
end

-- A picture over a line of text, for "nothing to show". Behaves like a font
-- string where the tools use it: :SetText(), :Show(), :Hide(), :SetPoint().
function Tools.NewEmpty(parent, picture)
    local e = CreateFrame("Frame", nil, parent)
    e:SetHeight(120)
    e.pic = e:CreateTexture(nil, "ARTWORK")
    e.pic:SetSize(64, 64)
    e.pic:SetPoint("TOP", 0, -2)
    e.pic:SetTexture(TEX .. picture)
    e.label = e:CreateFontString(nil, "OVERLAY")
    Tools.SetFont(e.label, 10, "")
    e.label:SetPoint("TOPLEFT", e.pic, "BOTTOMLEFT", -90, -6)
    e.label:SetPoint("TOPRIGHT", e.pic, "BOTTOMRIGHT", 90, -6)
    e.label:SetJustifyH("CENTER")
    e.label:SetWordWrap(true)
    e.label:SetTextColor(0.60, 0.64, 0.74, 1)
    function e:SetText(text) self.label:SetText(text) end
    e:Hide()
    return e
end

-- A pill button in the tools' style.
function Tools.NewButton(parent, text, width)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(width or 110, 22)
    b:SetBackdrop({ bgFile = WHITE8, edgeFile = WHITE8, edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 } })
    b:SetBackdropColor(0.16, 0.17, 0.22, 0.95)
    b:SetBackdropBorderColor(0.30, 0.33, 0.45, 0.8)
    b.label = b:CreateFontString(nil, "OVERLAY")
    Tools.SetFont(b.label, 10, "")
    b.label:SetPoint("CENTER")
    b.label:SetText(text)
    b.label:SetTextColor(0.92, 0.94, 0.98, 1)
    b:SetScript("OnEnter", function(x) x:SetBackdropColor(0.24, 0.26, 0.34, 1) end)
    b:SetScript("OnLeave", function(x) x:SetBackdropColor(0.16, 0.17, 0.22, 0.95) end)
    return b
end
