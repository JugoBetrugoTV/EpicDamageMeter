--[[
    EpicDamageMeter - Animations
    Reusable animation helpers for UI feedback.

    Pure-Lua, no XML. Each helper attaches an AnimationGroup or OnUpdate to
    the target frame and is self-cleaning (cancels any previous instance on
    the same frame to avoid stacking). Callers don't need to track tokens.

    Public API:
      EDM.Animations:Pulse(frame, opts)         -- breathing opacity loop
      EDM.Animations:Glow(frame, opts)          -- one-shot glow burst
      EDM.Animations:CountUp(fontString, from, to, opts) -- number tween
      EDM.Animations:Shimmer(frame, opts)       -- gradient slide-across
      EDM.Animations:RecordFlash(frame, opts)   -- celebratory record flash
      EDM.Animations:Shake(frame, opts)         -- small bump shake
      EDM.Animations:CancelAll(frame)           -- stop everything on frame
]]

local ADDON_NAME, EDM = ...

EDM.Animations = EDM.Animations or {}
local A = EDM.Animations

local pairs, ipairs, type = pairs, ipairs, type
local floor = math.floor
local abs = math.abs
local sin = math.sin
local pi = math.pi

-- Per-frame animation registry. Each frame can have one of each named
-- animation; starting a new one cancels the old.
local registry = setmetatable({}, { __mode = "k" })  -- weak-keyed

local function getSlot(frame, key)
    local f = registry[frame]
    if not f then f = {}; registry[frame] = f end
    return f, f[key]
end

local function cancel(frame, key)
    local f = registry[frame]
    if not f or not f[key] then return end
    local entry = f[key]
    if entry.ag and entry.ag.Stop then pcall(entry.ag.Stop, entry.ag) end
    if entry.ticker then pcall(entry.ticker.Cancel, entry.ticker) end
    if entry.cleanup then pcall(entry.cleanup) end
    f[key] = nil
end

function A:CancelAll(frame)
    local f = registry[frame]
    if not f then return end
    for k in pairs(f) do cancel(frame, k) end
end

-- Public targeted cancel: stop one named animation on a frame.
-- Other animations on the same frame keep running.
function A:Cancel(frame, name)
    cancel(frame, name)
end

-- Check whether a named animation is currently running on a frame.
function A:IsRunning(frame, name)
    local f = registry[frame]
    return f ~= nil and f[name] ~= nil
end

-- ---------------------------------------------------------------------------
-- Pulse: breathing alpha 1.0 <-> minAlpha, loops until cancelled.
-- opts: { minAlpha, duration, target }
--   target defaults to frame; useful when you want to pulse a sub-texture.
-- ---------------------------------------------------------------------------
function A:Pulse(frame, opts)
    if not frame then return end
    opts = opts or {}
    cancel(frame, "Pulse")
    local target = opts.target or frame
    local minA = opts.minAlpha or 0.4
    local dur = opts.duration or 0.6

    local ag = target:CreateAnimationGroup()
    ag:SetLooping("BOUNCE")

    local fade = ag:CreateAnimation("Alpha")
    fade:SetFromAlpha(1.0)
    fade:SetToAlpha(minA)
    fade:SetDuration(dur)
    fade:SetSmoothing("IN_OUT")

    ag:Play()

    local slot = getSlot(frame, "Pulse")
    slot.Pulse = { ag = ag, cleanup = function() target:SetAlpha(1) end }
end

-- ---------------------------------------------------------------------------
-- Glow: one-shot ring of light around a frame. Auto-cleans after duration.
-- opts: { color = {r,g,b}, duration, scaleUp }
-- ---------------------------------------------------------------------------
function A:Glow(frame, opts)
    if not frame then return end
    opts = opts or {}
    cancel(frame, "Glow")
    local color = opts.color or { r = 1, g = 0.9, b = 0.4 }
    local dur = opts.duration or 0.5
    local scaleUp = opts.scaleUp or 1.15

    local tex = frame:CreateTexture(nil, "OVERLAY")
    tex:SetBlendMode("ADD")
    tex:SetTexture("Interface\\Buttons\\WHITE8X8")
    tex:SetVertexColor(color.r or color[1] or 1,
                       color.g or color[2] or 1,
                       color.b or color[3] or 1,
                       0.4)
    tex:SetPoint("CENTER", frame, "CENTER")
    tex:SetSize(frame:GetWidth() + 8, frame:GetHeight() + 8)

    local ag = tex:CreateAnimationGroup()
    local scale = ag:CreateAnimation("Scale")
    scale:SetScale(scaleUp, scaleUp)
    scale:SetDuration(dur)
    scale:SetSmoothing("OUT")
    local fade = ag:CreateAnimation("Alpha")
    fade:SetFromAlpha(0.5)
    fade:SetToAlpha(0)
    fade:SetDuration(dur)
    fade:SetSmoothing("IN")

    ag:SetScript("OnFinished", function() tex:Hide(); tex:SetParent(nil) end)
    ag:Play()

    local slot = getSlot(frame, "Glow")
    slot.Glow = {
        ag = ag,
        cleanup = function() if tex then tex:Hide(); tex:SetParent(nil) end end,
    }
end

-- ---------------------------------------------------------------------------
-- CountUp: tween a FontString's number from `from` to `to` over duration.
-- opts: { duration, format, easing }
--   format default "%d", pass "%.1fk" / "%.2fM" / custom for big numbers.
--   easing: "linear" | "out" | "in" (default "out" feels best for DPS)
-- ---------------------------------------------------------------------------
local function easeOut(t)  return 1 - (1 - t) * (1 - t) end
local function easeIn(t)   return t * t end

function A:CountUp(fontString, from, to, opts)
    if not fontString or not fontString.SetText then return end
    opts = opts or {}
    cancel(fontString, "CountUp")
    local dur = opts.duration or 0.45
    local fmt = opts.format or "%d"
    local formatter = opts.formatter  -- function(v) -> string; takes priority over fmt
    local ease = ({ linear = function(t) return t end,
                    ["in"]  = easeIn,
                    out     = easeOut })[opts.easing or "out"]
    local start = GetTime()

    local function render(v)
        if formatter then
            fontString:SetText(formatter(v))
        else
            fontString:SetText(string.format(fmt, v))
        end
    end

    local ticker = C_Timer.NewTicker(0, function(self)
        local t = (GetTime() - start) / dur
        if t >= 1 then
            render(to)
            self:Cancel()
            cancel(fontString, "CountUp")
            return
        end
        local v = from + (to - from) * ease(t)
        render(v)
    end)

    local slot = getSlot(fontString, "CountUp")
    slot.CountUp = {
        ticker = ticker,
        cleanup = function() render(to) end,
    }
end

-- ---------------------------------------------------------------------------
-- Shimmer: a vertical light-band slides horizontally across `frame`.
-- Looping unless opts.once = true. Good for highlighting #1 rank.
-- opts: { color, duration, width, once }
-- ---------------------------------------------------------------------------
function A:Shimmer(frame, opts)
    if not frame then return end
    opts = opts or {}
    cancel(frame, "Shimmer")
    local color = opts.color or { 1, 1, 1, 0.45 }
    local dur = opts.duration or 1.6
    local width = opts.width or 24

    local band = frame:CreateTexture(nil, "OVERLAY")
    band:SetTexture("Interface\\Buttons\\WHITE8X8")
    band:SetBlendMode("ADD")
    band:SetVertexColor(color[1] or 1, color[2] or 1, color[3] or 1, color[4] or 0.45)
    band:SetSize(width, frame:GetHeight())
    band:SetPoint("LEFT", frame, "LEFT", -width, 0)
    band:SetGradient("HORIZONTAL",
        CreateColor(color[1] or 1, color[2] or 1, color[3] or 1, 0),
        CreateColor(color[1] or 1, color[2] or 1, color[3] or 1, color[4] or 0.45))

    local ag = band:CreateAnimationGroup()
    if not opts.once then ag:SetLooping("REPEAT") end
    local tr = ag:CreateAnimation("Translation")
    local fw = frame:GetWidth() or 200
    tr:SetOffset(fw + width * 2, 0)
    tr:SetDuration(dur)
    tr:SetSmoothing("IN_OUT")
    ag:SetScript("OnFinished", function()
        if opts.once and band then band:Hide(); band:SetParent(nil) end
    end)
    ag:Play()

    local slot = getSlot(frame, "Shimmer")
    slot.Shimmer = {
        ag = ag,
        cleanup = function() if band then band:Hide(); band:SetParent(nil) end end,
    }
end

-- ---------------------------------------------------------------------------
-- RecordFlash: celebratory full-frame flash for "new personal best" events.
-- White-out, fades to color, fades to zero. Layered over everything.
-- opts: { color, duration }
-- ---------------------------------------------------------------------------
function A:RecordFlash(frame, opts)
    if not frame then return end
    opts = opts or {}
    cancel(frame, "RecordFlash")
    local color = opts.color or { 1.0, 0.85, 0.30 }
    local dur = opts.duration or 0.9

    local flash = frame:CreateTexture(nil, "OVERLAY", nil, 7)
    flash:SetAllPoints(frame)
    flash:SetTexture("Interface\\Buttons\\WHITE8X8")
    flash:SetBlendMode("ADD")
    flash:SetVertexColor(1, 1, 1, 1)

    local ag = flash:CreateAnimationGroup()
    -- Pop: white -> color quickly
    local pop = ag:CreateAnimation("Alpha")
    pop:SetFromAlpha(0.85)
    pop:SetToAlpha(0.55)
    pop:SetDuration(0.08)
    pop:SetOrder(1)
    -- Hold a beat at color
    local hold = ag:CreateAnimation("Alpha")
    hold:SetFromAlpha(0.55)
    hold:SetToAlpha(0.55)
    hold:SetDuration(0.12)
    hold:SetOrder(2)
    -- Bleed out
    local fade = ag:CreateAnimation("Alpha")
    fade:SetFromAlpha(0.55)
    fade:SetToAlpha(0)
    fade:SetDuration(dur - 0.20)
    fade:SetSmoothing("OUT")
    fade:SetOrder(3)

    -- Mid-animation: tint the flash to `color` after the white pop.
    pop:SetScript("OnFinished", function()
        flash:SetVertexColor(color[1] or 1, color[2] or 1, color[3] or 1, 1)
    end)

    ag:SetScript("OnFinished", function()
        if flash then flash:Hide(); flash:SetParent(nil) end
    end)
    ag:Play()

    local slot = getSlot(frame, "RecordFlash")
    slot.RecordFlash = {
        ag = ag,
        cleanup = function() if flash then flash:Hide(); flash:SetParent(nil) end end,
    }
end

-- ---------------------------------------------------------------------------
-- Shake: small positional jitter for hit feedback / "no" buzz.
-- opts: { magnitude, duration }
-- ---------------------------------------------------------------------------
function A:Shake(frame, opts)
    if not frame then return end
    opts = opts or {}
    cancel(frame, "Shake")
    local mag = opts.magnitude or 4
    local dur = opts.duration or 0.25

    local startX, startY = nil, nil
    local startTime = GetTime()

    -- Snapshot anchor so we can restore.
    local point, relTo, relPoint, x, y = frame:GetPoint(1)
    startX, startY = x or 0, y or 0

    local ticker = C_Timer.NewTicker(0, function(self)
        local t = (GetTime() - startTime) / dur
        if t >= 1 then
            -- Restore
            pcall(frame.ClearAllPoints, frame)
            if point then
                pcall(frame.SetPoint, frame, point, relTo, relPoint, startX, startY)
            end
            self:Cancel()
            cancel(frame, "Shake")
            return
        end
        -- Damped oscillation: amplitude falls off, frequency stays ~12 Hz
        local damp = 1 - t
        local ox = sin(t * pi * 12) * mag * damp
        local oy = sin(t * pi * 14 + 1) * mag * damp * 0.6
        pcall(frame.ClearAllPoints, frame)
        if point then
            pcall(frame.SetPoint, frame, point, relTo, relPoint, startX + ox, startY + oy)
        end
    end)

    local slot = getSlot(frame, "Shake")
    slot.Shake = {
        ticker = ticker,
        cleanup = function()
            pcall(frame.ClearAllPoints, frame)
            if point then
                pcall(frame.SetPoint, frame, point, relTo, relPoint, startX, startY)
            end
        end,
    }
end

-- Smart number-format helper that callers can reuse for CountUp.
-- Returns a string like "1.23M", "456k", or "789".
function A.FormatBig(v)
    v = tonumber(v) or 0
    local av = abs(v)
    if av >= 1e9 then return string.format("%.2fB", v / 1e9) end
    if av >= 1e6 then return string.format("%.2fM", v / 1e6) end
    if av >= 1e3 then return string.format("%.1fk", v / 1e3) end
    return string.format("%d", floor(v + 0.5))
end
