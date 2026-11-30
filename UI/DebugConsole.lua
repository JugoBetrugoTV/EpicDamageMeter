--[[
    EpicDamageMeter – DebugConsole
    BugSack-style in-game debug window. Tabs at the bottom, Previous/Next
    navigation, scrollable text area, command input, Blizzard frame look.
    Toggle with /edm console.  Works on ALL clients (Retail + Classic).
]]

local ADDON_NAME, EDM = ...
EDM.DebugConsole = EDM.DebugConsole or {}
local DC = EDM.DebugConsole

local SF = _G.EDM_SF or function() end
local MAX_LINES = 500

-- Forever (1.60.x) belongs to the Mainline family: it has Retail's interface
-- templates, not those of the old 1.x clients.
local _build = select(4, GetBuildInfo()) or 0
local isRetail = _build >= 120000 or (_build >= 16000 and _build < 20000)

-- ────────────────────────────────────────────────────────────────────
--  Category colours
-- ────────────────────────────────────────────────────────────────────
local CAT_COLORS = {
    CORE    = "00ff00",
    COMBAT  = "ff8800",
    DATA    = "00ccff",
    PVP     = "ff00ff",
    UI      = "88ff88",
    GRAPH   = "ffff00",
    PARSER  = "cc88ff",
    ERROR   = "ff0000",
    WARN    = "ffaa00",
    SYSTEM  = "aaaaaa",
    CMD     = "55ddff",
    PERF    = "66ffcc",
    EVENT   = "88aaff",
    ADDON   = "ff88cc",
}

-- ────────────────────────────────────────────────────────────────────
--  State
-- ────────────────────────────────────────────────────────────────────
local allLines   = {}          -- { {cat=, formatted=, raw=}, ... }
local activeTab  = "all"       -- "all" | "errors" | "combat" | "system"
local filteredList = {}        -- indices into allLines for current tab
local currentIdx   = 0         -- index into filteredList (1-based)

-- Command history lives on DC so both standalone and embedded consoles share it
DC.cmdHistory    = DC.cmdHistory    or {}
DC.cmdHistoryIdx = DC.cmdHistoryIdx or 0

-- Callback for embedded console refresh (set by Config.lua)
DC._onLineAdded  = nil

-- Tab completion list
local completions = {
    "help", "clear", "diag", "errors", "log", "debug", "info",
    "events", "mem", "gc", "reset", "reload", "search", "profile",
    "segments", "fps", "api", "lua",
}

-- ────────────────────────────────────────────────────────────────────
--  Filter helpers
-- ────────────────────────────────────────────────────────────────────
local TAB_FILTER = {
    all     = nil,   -- show everything
    errors  = { ERROR = true, WARN = true },
    combat  = { COMBAT = true, PVP = true, PARSER = true, DATA = true },
    system  = { SYSTEM = true, CMD = true, PERF = true, EVENT = true, CORE = true },
}

local function RebuildFiltered()
    filteredList = {}
    local filter = TAB_FILTER[activeTab]
    for i, entry in ipairs(allLines) do
        if not filter or filter[entry.cat] then
            filteredList[#filteredList + 1] = i
        end
    end
    currentIdx = #filteredList  -- default to latest
end

-- ────────────────────────────────────────────────────────────────────
--  Frame references (set in Create)
-- ────────────────────────────────────────────────────────────────────
local window, textArea, countLabel, sessionLabel
local nextButton, prevButton
local inputFrame, tabs

-- ────────────────────────────────────────────────────────────────────
--  Display update (mirrors BugSack's updateSackDisplay)
-- ────────────────────────────────────────────────────────────────────
local function updateDisplay(forceRefresh)
    if not window or not window:IsShown() then return end

    if forceRefresh then
        RebuildFiltered()
    end

    local size = #filteredList
    if size > 0 then
        currentIdx = math.max(1, math.min(currentIdx, size))

        -- Build the visible text: show a window of lines around currentIdx
        -- For "all" view with lots of lines, show last 200 for performance
        local startI, endI
        if size <= 300 then
            startI, endI = 1, size
        else
            -- Show a block around currentIdx
            startI = math.max(1, currentIdx - 150)
            endI   = math.min(size, currentIdx + 150)
        end

        local parts = {}
        for i = startI, endI do
            local entry = allLines[filteredList[i]]
            if entry then
                parts[#parts + 1] = entry.formatted
            end
        end
        textArea:SetText(table.concat(parts, "\n"))
        countLabel:SetText(string.format("%d/%d", currentIdx, size))

        -- Session label shows the tab name + line count
        local tabNames = { all = "All", errors = "Errors", combat = "Combat", system = "System" }
        sessionLabel:SetText(string.format("|cff55ddffEDM Debug|r - |cff44ff44%s|r - |cffff8800%d entries|r",
            tabNames[activeTab] or "All", size))

        -- Scroll to bottom when showing latest
        if currentIdx >= size - 5 then
            C_Timer.After(0.02, function()
                if window and window.scroll then
                    local maxS = window.scroll:GetVerticalScrollRange()
                    window.scroll:SetVerticalScroll(maxS)
                end
            end)
        end

        nextButton:SetEnabled(currentIdx < size)
        prevButton:SetEnabled(currentIdx > 1)
    else
        textArea:SetText("|cff888888No entries for this filter.|r")
        countLabel:SetText("0/0")
        local tabNames = { all = "All", errors = "Errors", combat = "Combat", system = "System" }
        sessionLabel:SetText(string.format("|cff55ddffEDM Debug|r - |cff44ff44%s|r - |cff888888empty|r",
            tabNames[activeTab] or "All"))
        nextButton:Disable()
        prevButton:Disable()
    end

    -- Highlight active tab
    for _, t in ipairs(tabs) do
        if activeTab == t.tabKey then
            PanelTemplates_SelectTab(t)
        else
            PanelTemplates_DeselectTab(t)
        end
    end
end

-- ────────────────────────────────────────────────────────────────────
--  Tab click handler
-- ────────────────────────────────────────────────────────────────────
local function setActiveTab(tab)
    activeTab = type(tab) == "table" and tab.tabKey or tab
    updateDisplay(true)
end

-- ────────────────────────────────────────────────────────────────────
--  Create the frame (BugSack layout)
-- ────────────────────────────────────────────────────────────────────
function DC:Create()
    if window then return window end

    local defaultLevel = 1000
    local f = CreateFrame("Frame", "EDM_DebugConsole", UIParent)
    f:Hide()
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(defaultLevel)
    f:SetSize(800, 450)
    f:SetPoint("CENTER")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetClampedToScreen(true)
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetScript("OnShow", function() PlaySound(844) end)
    f:SetScript("OnHide", function() PlaySound(845) end)

    -- ── BugSack-style Blizzard borders ──
    local titlebg = f:CreateTexture(nil, "BORDER")
    titlebg:SetTexture(251966)
    titlebg:SetPoint("TOPLEFT", 9, -6)
    titlebg:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -28, -24)

    local dialogbg = f:CreateTexture(nil, "BACKGROUND")
    dialogbg:SetTexture(136548)
    dialogbg:SetPoint("TOPLEFT", 8, -12)
    dialogbg:SetPoint("BOTTOMRIGHT", -6, 8)
    dialogbg:SetTexCoord(0.255, 1, 0.29, 1)

    local topleft = f:CreateTexture(nil, "BORDER")
    topleft:SetTexture(251963)
    topleft:SetSize(64, 64)
    topleft:SetPoint("TOPLEFT")
    topleft:SetTexCoord(0.501953125, 0.625, 0, 1)

    local topright = f:CreateTexture(nil, "BORDER")
    topright:SetTexture(251963)
    topright:SetSize(64, 64)
    topright:SetPoint("TOPRIGHT")
    topright:SetTexCoord(0.625, 0.75, 0, 1)

    local top = f:CreateTexture(nil, "BORDER")
    top:SetTexture(251963)
    top:SetHeight(64)
    top:SetPoint("TOPLEFT", topleft, "TOPRIGHT")
    top:SetPoint("TOPRIGHT", topright, "TOPLEFT")
    top:SetTexCoord(0.25, 0.369140625, 0, 1)

    local bottomleft = f:CreateTexture(nil, "BORDER")
    bottomleft:SetTexture(251963)
    bottomleft:SetSize(64, 64)
    bottomleft:SetPoint("BOTTOMLEFT")
    bottomleft:SetTexCoord(0.751953125, 0.875, 0, 1)

    local bottomright = f:CreateTexture(nil, "BORDER")
    bottomright:SetTexture(251963)
    bottomright:SetSize(64, 64)
    bottomright:SetPoint("BOTTOMRIGHT")
    bottomright:SetTexCoord(0.875, 1, 0, 1)

    local bottom = f:CreateTexture(nil, "BORDER")
    bottom:SetTexture(251963)
    bottom:SetHeight(64)
    bottom:SetPoint("BOTTOMLEFT", bottomleft, "BOTTOMRIGHT")
    bottom:SetPoint("BOTTOMRIGHT", bottomright, "BOTTOMLEFT")
    bottom:SetTexCoord(0.376953125, 0.498046875, 0, 1)

    local left = f:CreateTexture(nil, "BORDER")
    left:SetTexture(251963)
    left:SetWidth(64)
    left:SetPoint("TOPLEFT", topleft, "BOTTOMLEFT")
    left:SetPoint("BOTTOMLEFT", bottomleft, "TOPLEFT")
    left:SetTexCoord(0.001953125, 0.125, 0, 1)

    local right = f:CreateTexture(nil, "BORDER")
    right:SetTexture(251963)
    right:SetWidth(64)
    right:SetPoint("TOPRIGHT", topright, "BOTTOMRIGHT")
    right:SetPoint("BOTTOMRIGHT", bottomright, "TOPRIGHT")
    right:SetTexCoord(0.1171875, 0.2421875, 0, 1)

    -- ── Close button ──
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetFrameLevel(defaultLevel + 1)
    close:SetPoint("TOPRIGHT", isRetail and -3 or 2, isRetail and -3 or 1)
    close:SetScript("OnClick", function() DC:Hide() end)

    -- ── Title area ──
    countLabel = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    countLabel:SetPoint("TOPRIGHT", titlebg, -6, -3)
    countLabel:SetJustifyH("RIGHT")
    countLabel:SetTextColor(1, 1, 1, 1)

    sessionLabel = CreateFrame("Button", nil, f)
    sessionLabel:SetNormalFontObject("GameFontNormalLeft")
    sessionLabel:SetHighlightFontObject("GameFontHighlightLeft")
    sessionLabel:SetPoint("TOPLEFT", titlebg, 6, -1)
    sessionLabel:SetPoint("BOTTOMRIGHT", titlebg, "BOTTOMRIGHT", -60, 1)
    sessionLabel:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
    sessionLabel:SetScript("OnMouseDown", function() f:StartMoving() end)
    sessionLabel:SetScript("OnMouseUp", function() f:StopMovingOrSizing() end)
    sessionLabel:SetScript("OnHide", function() f:StopMovingOrSizing() end)

    -- ── Bottom buttons ──
    nextButton = CreateFrame("Button", "EDM_DCNext", f, "UIPanelButtonTemplate")
    nextButton:SetPoint("BOTTOMRIGHT", f, -11, 16)
    nextButton:SetSize(130, 30)
    nextButton:SetText("Next >")
    nextButton:SetScript("OnClick", function()
        if IsShiftKeyDown() then
            currentIdx = #filteredList
        else
            currentIdx = math.min(currentIdx + 1, #filteredList)
        end
        updateDisplay()
    end)

    prevButton = CreateFrame("Button", "EDM_DCPrev", f, "UIPanelButtonTemplate")
    prevButton:SetPoint("BOTTOMLEFT", f, 14, 16)
    prevButton:SetSize(130, 30)
    prevButton:SetText("< Previous")
    prevButton:SetScript("OnClick", function()
        if IsShiftKeyDown() then
            currentIdx = 1
        else
            currentIdx = math.max(currentIdx - 1, 1)
        end
        updateDisplay()
    end)

    -- ── Clear + Diagnostic buttons (between Prev and Next) ──
    local clearBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    clearBtn:SetSize(80, 30)
    clearBtn:SetPoint("LEFT", prevButton, "RIGHT", 4, 0)
    clearBtn:SetText("Clear")
    clearBtn:SetScript("OnClick", function() DC:Clear() end)

    local diagBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    diagBtn:SetSize(100, 30)
    diagBtn:SetPoint("LEFT", clearBtn, "RIGHT", 4, 0)
    diagBtn:SetText("Diagnostic")
    diagBtn:SetScript("OnClick", function() DC:ProcessCommand("diag") end)

    local errBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    errBtn:SetSize(80, 30)
    errBtn:SetPoint("LEFT", diagBtn, "RIGHT", 4, 0)
    errBtn:SetText("Errors")
    errBtn:SetScript("OnClick", function() DC:ProcessCommand("errors") end)

    local memBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    memBtn:SetSize(60, 30)
    memBtn:SetPoint("LEFT", errBtn, "RIGHT", 4, 0)
    memBtn:SetText("Mem")
    memBtn:SetScript("OnClick", function() DC:ProcessCommand("mem") end)

    -- ── Command input line ──
    inputFrame = CreateFrame("EditBox", "EDM_DCInput", f, "BackdropTemplate")
    inputFrame:SetHeight(22)
    inputFrame:SetPoint("BOTTOMLEFT", 14, 50)
    inputFrame:SetPoint("BOTTOMRIGHT", -14, 50)
    inputFrame:SetBackdrop({
        bgFile   = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = nil,
        insets   = { left = 0, right = 0, top = 0, bottom = 0 },
        tile     = true,
        tileSize = 16,
        edgeSize = 1,
    })
    inputFrame:SetBackdropColor(0, 0, 0, 0.5)
    inputFrame:SetAutoFocus(false)
    inputFrame:SetFontObject(ChatFontNormal)
    inputFrame:SetTextInsets(20, 6, 0, 0)
    inputFrame:SetMaxLetters(300)

    local prompt = inputFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    prompt:SetPoint("LEFT", 4, 0)
    prompt:SetTextColor(0.50, 0.80, 1.0, 1)
    prompt:SetText("> ")

    inputFrame:SetScript("OnEnterPressed", function(self)
        local cmd = self:GetText()
        self:SetText("")
        if cmd and cmd ~= "" then
            DC:ProcessCommand(cmd)
        end
    end)
    inputFrame:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    inputFrame:SetScript("OnTabPressed", function(self)
        local text = self:GetText():lower()
        if text == "" then return end
        for _, c in ipairs(completions) do
            if c:sub(1, #text) == text and c ~= text then
                self:SetText(c)
                self:SetCursorPosition(#c)
                return
            end
        end
    end)

    -- Command history (uses shared DC.cmdHistory)
    inputFrame:SetScript("OnKeyDown", function(self, key)
        local hist = DC.cmdHistory
        if key == "UP" then
            if #hist > 0 then
                DC.cmdHistoryIdx = math.min(DC.cmdHistoryIdx + 1, #hist)
                self:SetText(hist[#hist - DC.cmdHistoryIdx + 1] or "")
            end
        elseif key == "DOWN" then
            DC.cmdHistoryIdx = math.max(DC.cmdHistoryIdx - 1, 0)
            if DC.cmdHistoryIdx > 0 then
                self:SetText(hist[#hist - DC.cmdHistoryIdx + 1] or "")
            else
                self:SetText("")
            end
        end
    end)

    -- ── Scroll frame + text area ──
    local scroll = CreateFrame("ScrollFrame", "EDM_DCScroll", f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -36)
    scroll:SetPoint("BOTTOMRIGHT", inputFrame, "TOPRIGHT", -24, 6)
    f.scroll = scroll

    textArea = CreateFrame("EditBox", "EDM_DCScrollText", scroll)
    textArea:SetTextColor(0.5, 0.5, 0.5, 1)
    textArea:SetAutoFocus(false)
    textArea:SetMultiLine(true)
    textArea:SetFontObject(GameFontHighlightSmall)
    textArea:SetMaxLetters(99999)
    textArea:EnableMouse(true)
    textArea:SetScript("OnEscapePressed", textArea.ClearFocus)
    textArea:SetWidth(740)
    scroll:SetScrollChild(textArea)

    -- ── Bottom tabs (BugSack style) ──
    -- Forever is neither Retail nor the old interface, so ask the client which
    -- of the two it carries; a missing template raises at CreateFrame.
    local tabTemplate = isRetail and "CharacterFrameTabTemplate" or "CharacterFrameTabButtonTemplate"
    if C_XMLUtil and C_XMLUtil.GetTemplateInfo then
        local function has(name) local ok, info = pcall(C_XMLUtil.GetTemplateInfo, name); return ok and info ~= nil end
        if not has(tabTemplate) then
            tabTemplate = has("CharacterFrameTabTemplate") and "CharacterFrameTabTemplate"
                or has("PanelTabButtonTemplate") and "PanelTabButtonTemplate"
                or "UIPanelButtonTemplate"
        end
    end

    local tabAll = CreateFrame("Button", "EDM_DCTabAll", f, tabTemplate)
    tabAll:SetPoint("TOPLEFT", f, "BOTTOMLEFT", isRetail and 10 or 0, isRetail and 6 or 8)
    tabAll:SetText("All")
    tabAll:SetScript("OnLoad", nil)
    tabAll:SetScript("OnShow", nil)
    tabAll:SetScript("OnClick", setActiveTab)
    tabAll.tabKey = "all"

    local tabErrors = CreateFrame("Button", "EDM_DCTabErrors", f, tabTemplate)
    tabErrors:SetPoint("LEFT", tabAll, "RIGHT")
    tabErrors:SetText("Errors")
    tabErrors:SetScript("OnLoad", nil)
    tabErrors:SetScript("OnShow", nil)
    tabErrors:SetScript("OnClick", setActiveTab)
    tabErrors.tabKey = "errors"

    local tabCombat = CreateFrame("Button", "EDM_DCTabCombat", f, tabTemplate)
    tabCombat:SetPoint("LEFT", tabErrors, "RIGHT")
    tabCombat:SetText("Combat / PvP")
    tabCombat:SetScript("OnLoad", nil)
    tabCombat:SetScript("OnShow", nil)
    tabCombat:SetScript("OnClick", setActiveTab)
    tabCombat.tabKey = "combat"

    local tabSystem = CreateFrame("Button", "EDM_DCTabSystem", f, tabTemplate)
    tabSystem:SetPoint("LEFT", tabCombat, "RIGHT")
    tabSystem:SetText("System")
    tabSystem:SetScript("OnLoad", nil)
    tabSystem:SetScript("OnShow", nil)
    tabSystem:SetScript("OnClick", setActiveTab)
    tabSystem.tabKey = "system"

    tabs = { tabAll, tabErrors, tabCombat, tabSystem }
    local tabSize = (isRetail and 480 or 500) / #tabs
    for i, t in ipairs(tabs) do
        PanelTemplates_TabResize(t, nil, tabSize, tabSize)
        if i == 1 then
            PanelTemplates_SelectTab(t)
        else
            PanelTemplates_DeselectTab(t)
        end
    end

    -- ESC to close
    tinsert(UISpecialFrames, "EDM_DebugConsole")

    window = f
    self.frame = f

    -- Welcome messages
    self:AddLine("SYSTEM", "EDM Debug Console v" .. (EDM.Constants and EDM.Constants.VERSION or "?"))
    self:AddLine("SYSTEM", "Type 'help' for commands. Tab to autocomplete.")

    return f
end

-- ────────────────────────────────────────────────────────────────────
--  Output management
-- ────────────────────────────────────────────────────────────────────

function DC:AddLine(category, text)
    category = category or "SYSTEM"
    local hex = CAT_COLORS[category] or "aaaaaa"
    local ts  = date("%H:%M:%S")
    local formatted = string.format("|cff%s[%s %s]|r %s", hex, ts, category, tostring(text))

    allLines[#allLines + 1] = { cat = category, formatted = formatted, raw = tostring(text) }
    while #allLines > MAX_LINES do table.remove(allLines, 1) end

    -- If the standalone window is showing, refresh
    if window and window:IsShown() then
        RebuildFiltered()
        currentIdx = #filteredList
        updateDisplay()
    end

    -- Notify embedded console (Config.lua) if callback is registered
    if DC._onLineAdded then
        DC._onLineAdded()
    end
end

function DC:Clear()
    allLines = {}
    filteredList = {}
    currentIdx = 0
    if textArea then textArea:SetText("") end
    self:AddLine("SYSTEM", "Console cleared.")
end

function DC:RefreshOutput()
    updateDisplay(true)
end

--- Return the full allLines table (used by embedded console in Config.lua)
function DC:GetAllLines()
    return allLines
end

--- Return the category colour table (for external consumers)
function DC:GetCatColors()
    return CAT_COLORS
end

-- ────────────────────────────────────────────────────────────────────
--  Command processor
-- ────────────────────────────────────────────────────────────────────

function DC:ProcessCommand(cmd)
    -- Store in shared history (accessible to both standalone + embedded console)
    local hist = DC.cmdHistory
    if hist[#hist] ~= cmd then
        hist[#hist + 1] = cmd
    end
    DC.cmdHistoryIdx = 0

    self:AddLine("CMD", "> " .. cmd)

    local lower = cmd:lower():match("^%s*(.-)%s*$") or ""

    if lower == "help" then
        self:AddLine("SYSTEM", "---- Available Commands ----")
        self:AddLine("SYSTEM", "  help          Show this help")
        self:AddLine("SYSTEM", "  clear         Clear console output")
        self:AddLine("SYSTEM", "  diag          Run full diagnostic scan")
        self:AddLine("SYSTEM", "  errors        Show recent captured errors")
        self:AddLine("SYSTEM", "  log [n] [cat] Show last N debug entries")
        self:AddLine("SYSTEM", "  debug on|off  Toggle debug mode")
        self:AddLine("SYSTEM", "  info          Show addon + client info")
        self:AddLine("SYSTEM", "  events        Show registered event stats")
        self:AddLine("SYSTEM", "  mem           Show memory usage")
        self:AddLine("SYSTEM", "  gc            Force garbage collection")
        self:AddLine("SYSTEM", "  segments      Show stored segment info")
        self:AddLine("SYSTEM", "  search <text> Search log for text")
        self:AddLine("SYSTEM", "  fps           Show current framerate")
        self:AddLine("SYSTEM", "  profile       Show current profile info")
        self:AddLine("SYSTEM", "  api           Check WoW API availability")
        self:AddLine("SYSTEM", "  lua <code>    Execute Lua code")
        self:AddLine("SYSTEM", "  reset         Reset all combat data")
        self:AddLine("SYSTEM", "  reload        ReloadUI")
        self:AddLine("SYSTEM", "----------------------------")

    elseif lower == "clear" then
        self:Clear()

    elseif lower == "diag" then
        if EDM.Utils and EDM.Utils.RunDiagnostic then
            self:AddLine("SYSTEM", "---- Diagnostic Scan ----")
            local results = EDM.Utils.RunDiagnostic()
            local passes, fails = 0, 0
            for _, r in ipairs(results) do
                if r.ok then passes = passes + 1 else fails = fails + 1 end
                local icon = r.ok and "|cff00ff00PASS|r" or "|cffff0000FAIL|r"
                self:AddLine("SYSTEM", string.format("  %s  %s: %s", icon, r.name, r.detail or ""))
            end
            local summary = string.format("  -- %d passed, %d failed --", passes, fails)
            self:AddLine(fails > 0 and "WARN" or "SYSTEM", summary)
        else
            self:AddLine("ERROR", "Diagnostic not available (Utils.RunDiagnostic missing)")
        end

    elseif lower == "errors" then
        local log = EDM.Utils and EDM.Utils._errorLog
        if log and #log > 0 then
            local count = math.min(#log, 25)
            self:AddLine("ERROR", "Last " .. count .. " of " .. #log .. " errors:")
            for i = #log, math.max(#log - count + 1, 1), -1 do
                local e = log[i]
                self:AddLine("ERROR", string.format("  [%s] %s: %s",
                    e.time or "?", e.system or "?", e.msg or "?"))
            end
        else
            self:AddLine("SYSTEM", "No errors recorded.")
        end

    elseif lower:match("^log") then
        local args = lower:sub(4):match("^%s*(.-)%s*$") or ""
        local count = tonumber(args:match("(%d+)")) or 20
        local catFilter = args:match("%a+$")
        if catFilter then catFilter = catFilter:upper() end

        local log = EDM.Utils and EDM.Utils._debugLog
        if log and #log > 0 then
            self:AddLine("SYSTEM", "Debug log (last " .. count ..
                (catFilter and ", filter=" .. catFilter or "") .. "):")
            local shown = 0
            for i = #log, 1, -1 do
                if shown >= count then break end
                local entry = log[i]
                if not catFilter or (entry.cat and entry.cat:upper() == catFilter) then
                    self:AddLine(entry.cat or "SYSTEM",
                        string.format("[%s] %s", entry.time or "?", entry.msg or ""))
                    shown = shown + 1
                end
            end
            if shown == 0 then
                self:AddLine("SYSTEM", "  (no matching entries)")
            end
        else
            self:AddLine("SYSTEM", "Debug log empty.")
        end

    elseif lower == "debug on" then
        if EDM.db and EDM.db.profile then
            EDM.db.profile.advanced = EDM.db.profile.advanced or {}
            EDM.db.profile.advanced.debugMode = true
            self:AddLine("SYSTEM", "Debug mode: |cff00ff00ON|r")
        end
    elseif lower == "debug off" then
        if EDM.db and EDM.db.profile then
            EDM.db.profile.advanced = EDM.db.profile.advanced or {}
            EDM.db.profile.advanced.debugMode = false
            self:AddLine("SYSTEM", "Debug mode: |cffff0000OFF|r")
        end

    elseif lower == "info" then
        local C = EDM.Constants
        self:AddLine("SYSTEM", "---- Addon Info ----")
        self:AddLine("SYSTEM", "  Addon: EpicDamageMeter v" .. (C and C.VERSION or "?"))
        self:AddLine("SYSTEM", "  TOC: " .. tostring(EDM.tocVersion or "?"))
        local client = EDM.isRetail and "Retail (Midnight)" or
            EDM.isTBC and "TBC Anniversary" or EDM.isWrath and "Wrath Titan Forged" or
            EDM.isMoP and "MoP Classic" or EDM.isForever and "Forever (Classic+)" or
            EDM.isVanilla and "Classic Era" or "Unknown"
        self:AddLine("SYSTEM", "  Client: " .. client)
        self:AddLine("SYSTEM", "  Retail: " .. tostring(EDM.isRetail or false))
        self:AddLine("SYSTEM", "  M+ support: " .. tostring(EDM.hasMythicPlus or false))
        local dbg = EDM.db and EDM.db.profile and EDM.db.profile.advanced
            and EDM.db.profile.advanced.debugMode
        self:AddLine("SYSTEM", "  Debug: " .. (dbg and "|cff00ff00ON|r" or "|cffff0000OFF|r"))
        local mem = GetAddOnMemoryUsage and GetAddOnMemoryUsage("EpicDamageMeter")
        if mem then
            self:AddLine("SYSTEM", string.format("  Memory: %.1f KB (%.2f MB)", mem, mem / 1024))
        end
        self:AddLine("SYSTEM", "  Locale: " .. (GetLocale and GetLocale() or "?"))
        self:AddLine("SYSTEM", "--------------------")

    elseif lower == "events" then
        self:AddLine("SYSTEM", "---- Event Stats ----")
        local debugLog = EDM.Utils and EDM.Utils._debugLog or {}
        self:AddLine("SYSTEM", "  Debug log entries: " .. #debugLog)
        local errorLog = EDM.Utils and EDM.Utils._errorLog or {}
        self:AddLine("SYSTEM", "  Error log entries: " .. #errorLog)
        local cats = {}
        for _, e in ipairs(debugLog) do
            local c = e.cat or "UNKNOWN"
            cats[c] = (cats[c] or 0) + 1
        end
        if next(cats) then
            self:AddLine("SYSTEM", "  Log by category:")
            for cat, n in pairs(cats) do
                local hex = CAT_COLORS[cat] or "aaaaaa"
                self:AddLine("SYSTEM", string.format("    |cff%s%s|r: %d", hex, cat, n))
            end
        end

    elseif lower == "mem" then
        -- Midnight 12.0 moved the addon globals under C_AddOns. Old globals
        -- (GetNumAddOns, GetAddOnInfo, IsAddOnLoaded, GetAddOnMemoryUsage,
        -- UpdateAddOnMemoryUsage) are nil — calling them crashes the command.
        local A = _G.C_AddOns or _G
        local UpdateMem   = A.UpdateAddOnMemoryUsage or _G.UpdateAddOnMemoryUsage
        local GetMem      = A.GetAddOnMemoryUsage or _G.GetAddOnMemoryUsage
        local NumAddOns   = A.GetNumAddOns or _G.GetNumAddOns
        local GetInfo     = A.GetAddOnInfo or _G.GetAddOnInfo
        local IsLoaded    = A.IsAddOnLoaded or _G.IsAddOnLoaded

        if UpdateMem then pcall(UpdateMem) end

        if GetMem then
            local mem = GetMem("EpicDamageMeter") or 0
            self:AddLine("PERF", string.format("EpicDamageMeter: %.1f KB (%.2f MB)", mem, mem / 1024))
        else
            self:AddLine("ERROR", "Memory API unavailable on this client.")
            return
        end

        local addons = {}
        local count = (NumAddOns and NumAddOns()) or 0
        for i = 1, count do
            local name = GetInfo and GetInfo(i)
            local loaded = IsLoaded and IsLoaded(i)
            if name and loaded then
                local m = (GetMem and GetMem(name)) or 0
                addons[#addons + 1] = { name = name, mem = m }
            end
        end
        table.sort(addons, function(a, b) return a.mem > b.mem end)
        if #addons > 0 then
            self:AddLine("PERF", "Top 5 addons by memory:")
            for i = 1, math.min(5, #addons) do
                local a = addons[i]
                self:AddLine("PERF", string.format("  %d. %s: %.1f KB", i, a.name, a.mem))
            end
        end

    elseif lower == "last" or lower == "error last" then
        -- Full dump of the most recent captured error: message + full stack
        -- + first ~12 local variables (truncated). Useful when the one-liner
        -- in the console isn't enough to find the bug.
        local e = DC._lastError
        if not e then
            self:AddLine("SYSTEM", "No error has been captured yet.")
            return
        end
        self:AddLine("ERROR", "──── Last error (" .. e.time .. ", " .. e.system .. ") ────")
        if e.count and e.count > 1 then
            self:AddLine("ERROR", string.format("  Count: %d occurrences", e.count))
        end
        self:AddLine("ERROR", "Message:")
        -- Wrap long messages across multiple lines (~100 chars each).
        local m = e.msg or ""
        for i = 1, #m, 100 do
            self:AddLine("ERROR", "  " .. m:sub(i, i + 99))
        end
        if e.stack and e.stack ~= "" then
            self:AddLine("ERROR", "Stack:")
            for line in e.stack:gmatch("[^\n]+") do
                self:AddLine("ERROR", "  " .. line:gsub("^%s+", ""))
            end
        end
        if e.locals then
            self:AddLine("ERROR", "Locals (first 12):")
            local n = 0
            for line in tostring(e.locals):gmatch("[^\n]+") do
                n = n + 1
                if n > 12 then
                    self:AddLine("ERROR", "  ...")
                    break
                end
                self:AddLine("ERROR", "  " .. line:gsub("^%s+", ""))
            end
        end

    elseif lower == "gc" then
        local before = collectgarbage("count")
        collectgarbage("collect")
        local after = collectgarbage("count")
        self:AddLine("PERF", string.format("GC: %.1f KB freed (%.1f KB -> %.1f KB)",
            before - after, before, after))

    elseif lower == "segments" then
        local DB = EDM.Database
        if DB and DB.Data then
            self:AddLine("DATA", "---- Segments ----")
            local seg = DB.Data.currentSegment
            if seg then
                local dur = tonumber(tostring(seg.duration or 0)) or 0
                local dmg = tonumber(tostring(seg.totalDamage or 0)) or 0
                local heal = tonumber(tostring(seg.totalHealing or 0)) or 0
                local nP = seg.players and EDM.Utils.TableCount(seg.players) or 0
                self:AddLine("DATA", string.format("  Current: dur=%.1fs  dmg=%d  heal=%d  players=%d",
                    dur, dmg, heal, nP))
            else
                self:AddLine("DATA", "  No active segment")
            end
            local nSegs = DB.Data.segments and #DB.Data.segments or 0
            self:AddLine("DATA", "  Stored segments: " .. nSegs)
            for i = 1, math.min(nSegs, 5) do
                local s = DB.Data.segments[i]
                if s then
                    local d = tonumber(tostring(s.duration or 0)) or 0
                    local dm = tonumber(tostring(s.totalDamage or 0)) or 0
                    self:AddLine("DATA", string.format("    [%d] dur=%.1fs  dmg=%d", i, d, dm))
                end
            end
        else
            self:AddLine("WARN", "Database not initialized")
        end

    elseif lower:match("^search%s+.+") then
        local pattern = lower:match("^search%s+(.+)")
        self:AddLine("SYSTEM", "Search: '" .. pattern .. "' ...")
        local matches = 0
        for _, entry in ipairs(allLines) do
            if entry.raw and entry.raw:lower():find(pattern, 1, true) then
                self:AddLine("SYSTEM", "  >> " .. entry.formatted)
                matches = matches + 1
            end
        end
        self:AddLine("SYSTEM", matches > 0 and ("Found " .. matches .. " matches.") or "No matches found.")

    elseif lower == "fps" then
        local fps = GetFramerate and GetFramerate() or 0
        local lat = 0
        if GetNetStats then
            local _, _, lagHome, lagWorld = GetNetStats()
            lat = lagWorld or lagHome or 0
        end
        self:AddLine("PERF", string.format("FPS: %.1f  |  Latency: %dms", fps, lat))

    elseif lower == "profile" then
        if EDM.db then
            self:AddLine("DATA", "---- Profile ----")
            local current = EDM.db:GetCurrentProfile()
            self:AddLine("DATA", "  Active: " .. (current or "?"))
            local profiles = EDM.db:GetProfiles()
            if profiles then
                self:AddLine("DATA", "  Available: " .. table.concat(profiles, ", "))
            end
        else
            self:AddLine("WARN", "Database not ready")
        end

    elseif lower == "api" then
        self:AddLine("SYSTEM", "---- WoW API Check ----")
        local apis = {
            {"C_DamageMeter",            C_DamageMeter ~= nil},
            {"issecretvalue",            issecretvalue ~= nil},
            {"AbbreviateNumbers",        AbbreviateNumbers ~= nil},
            {"C_PvP",                    C_PvP ~= nil},
            {"C_MythicPlus",             C_MythicPlus ~= nil},
            {"C_ChallengeMode",          C_ChallengeMode ~= nil},
            {"C_Timer",                  C_Timer ~= nil},
            {"C_NamePlate",              C_NamePlate ~= nil},
            {"C_RestrictedActions",       C_RestrictedActions ~= nil},
            {"GetSpecialization",         GetSpecialization ~= nil},
            {"UnitDetailedThreatSituation", UnitDetailedThreatSituation ~= nil},
        }
        for _, t in ipairs(apis) do
            local icon = t[2] and "|cff00ff00OK|r" or "|cffff5555X|r"
            self:AddLine("SYSTEM", "  " .. icon .. "  " .. t[1])
        end

    elseif lower:match("^lua%s+.+") then
        local code = cmd:match("^%s*[Ll][Uu][Aa]%s+(.+)")
        if code then
            local fn, err = loadstring(code)
            if not fn then
                self:AddLine("ERROR", "Syntax error: " .. tostring(err))
            else
                setfenv(fn, setmetatable({
                    EDM = EDM,
                    DC  = DC,
                    print = function(...)
                        local parts = {}
                        for i = 1, select("#", ...) do
                            local v = select(i, ...)
                            -- tostring() of a secret stays secret and table.concat raises on it
                            parts[#parts + 1] = (issecretvalue and issecretvalue(v)) and "<secret value>" or tostring(v)
                        end
                        DC:AddLine("CORE", table.concat(parts, "  "))
                    end,
                }, { __index = _G }))
                local ok, result = pcall(fn)
                if ok then
                    if result ~= nil then
                        self:AddLine("CORE", "=> " .. tostring(result))
                    else
                        self:AddLine("CORE", "=> (no return value)")
                    end
                else
                    self:AddLine("ERROR", "Runtime error: " .. tostring(result))
                end
            end
        end

    elseif lower == "reset" then
        if EDM.Core and EDM.Core.Reset then
            EDM.Core:Reset()
            self:AddLine("SYSTEM", "Combat data reset.")
        else
            self:AddLine("WARN", "Core.Reset not available")
        end

    elseif lower == "reload" then
        ReloadUI()

    else
        self:AddLine("ERROR", "Unknown command: " .. cmd)
        self:AddLine("SYSTEM", "Type 'help' for available commands.")
    end
end

-- ────────────────────────────────────────────────────────────────────
--  Toggle / Show / Hide
-- ────────────────────────────────────────────────────────────────────

function DC:Toggle()
    if not window then self:Create() end
    if window:IsShown() then
        window:Hide()
    else
        window:Show()
        updateDisplay(true)
        inputFrame:SetFocus()
    end
end

function DC:Show()
    if not window then self:Create() end
    window:Show()
    updateDisplay(true)
end

function DC:Hide()
    if window then window:Hide() end
end

function DC:IsShown()
    return window and window:IsShown()
end

-- ────────────────────────────────────────────────────────────────────
--  Hook into Utils.DebugCat and Utils.LogError to mirror to console
-- ────────────────────────────────────────────────────────────────────

local hookInstalled = false
local function InstallHooks()
    if hookInstalled then return end
    hookInstalled = true

    local Utils = EDM.Utils
    if not Utils then return end

    if Utils.DebugCat then
        local origDebugCat = Utils.DebugCat
        Utils.DebugCat = function(cat, ...)
            origDebugCat(cat, ...)
            local parts = {}
            for i = 1, select("#", ...) do
                local v = select(i, ...)
                -- tostring() of a secret stays secret and table.concat raises on it
                parts[#parts + 1] = (issecretvalue and issecretvalue(v)) and "<secret value>" or tostring(v)
            end
            DC:AddLine(cat, table.concat(parts, " "))
        end
    end

    if Utils.LogError then
        local origLogError = Utils.LogError
        Utils.LogError = function(system, ...)
            origLogError(system, ...)
            local parts = {}
            for i = 1, select("#", ...) do
                local v = select(i, ...)
                -- tostring() of a secret stays secret and table.concat raises on it
                parts[#parts + 1] = (issecretvalue and issecretvalue(v)) and "<secret value>" or tostring(v)
            end
            DC:AddLine("ERROR", "[" .. (system or "?") .. "] " .. table.concat(parts, " "))
        end
    end

    if Utils.Debug then
        local origDebug = Utils.Debug
        Utils.Debug = function(...)
            origDebug(...)
            local parts = {}
            for i = 1, select("#", ...) do
                local v = select(i, ...)
                -- tostring() of a secret stays secret and table.concat raises on it
                parts[#parts + 1] = (issecretvalue and issecretvalue(v)) and "<secret value>" or tostring(v)
            end
            DC:AddLine("CORE", table.concat(parts, " "))
        end
    end
end

-- ────────────────────────────────────────────────────────────────────
--  Capture real Lua errors (like BugSack does)
--  Hooks BugGrabber if available, otherwise wraps seterrorhandler.
--  Only captures errors originating from EpicDamageMeter files.
-- ────────────────────────────────────────────────────────────────────

local errorHookInstalled = false

-- On 12.x an error raised while handling a protected value carries that value
-- in its message or its stack, and then the whole string is secret. This hook
-- sees EVERY error in the client, not just ours, and nearly everything it does
-- with the text -- find, match, #, ==, concatenation -- raises on a secret.
-- So one unreadable error from anywhere turned into a warning from us, once
-- per error: 1743 of them in a single report. Unreadable parts are swapped for
-- a marker before anything touches them.
local SECRET_MARK = "<secret value>"
local function unsecret(s)
    if issecretvalue and issecretvalue(s) then return SECRET_MARK end
    return s
end

local function IsEDMError(msg, stack)
    -- Callers pass unsecret()ed values; checked again here because a raise in
    -- this spot is multiplied by every error the client produces.
    msg, stack = unsecret(msg), unsecret(stack)
    if type(msg) == "string" and msg:find("EpicDamageMeter", 1, true) then return true end
    if type(stack) == "string" and stack:find("EpicDamageMeter", 1, true) then return true end
    return false
end

-- Extract a human-readable message from an error object. Errors can be:
--   * Plain strings (seterrorhandler classic path)
--   * BugGrabber tables with field .msg (note: .msg, NOT .message)
--   * Custom error({ ... }) tables with any field names
--   * Arbitrary tables thrown by tainted Blizzard callbacks
local function extractMessage(errObj)
    local t = type(errObj)
    if t == "string" then return errObj end
    if t ~= "table" then return tostring(errObj) end

    -- Probe common field names in order of likelihood.
    for _, key in ipairs({ "msg", "message", "error", "errorMessage", "text", "what", "desc", "reason" }) do
        local v = errObj[key]
        -- The field is there, it is just unreadable; say so instead of
        -- comparing it, which would raise.
        if issecretvalue and issecretvalue(v) then return SECRET_MARK end
        if type(v) == "string" and v ~= "" then return v end
    end

    -- Fall back to serialising a few primitive fields so we at least see
    -- *something* concrete in the log instead of "table: 0xDEADBEEF".
    local parts = {}
    for k, v in pairs(errObj) do
        local tv = type(v)
        if (tv == "string" or tv == "number" or tv == "boolean") and tostring(k) ~= "_index"
           and not (issecretvalue and issecretvalue(v)) then
            parts[#parts + 1] = string.format("%s=%s", tostring(k), tostring(v))
            if #parts >= 4 then break end
        end
    end
    if #parts > 0 then return "[table] " .. table.concat(parts, " | ") end
    return tostring(errObj)
end

-- Pull a stack out of an error object whatever field name BugGrabber or a
-- custom thrower happens to use.
local function extractStack(errObj)
    if type(errObj) == "table" then
        return errObj.stack or errObj.stackTrace or errObj.traceback or errObj.callstack or ""
    end
    return ""
end

local function OnLuaError(errObj)
    -- Everything below compares, measures and slices these strings, so they
    -- are made readable here, once, before any of that happens.
    local msg    = unsecret(extractMessage(errObj))
    local stack  = unsecret(extractStack(errObj))
    local count  = (type(errObj) == "table" and (errObj.counter or errObj.count)) or 1
    if issecretvalue and issecretvalue(count) then count = 1 end
    local locals = type(errObj) == "table" and errObj.locals or nil

    if (not stack or stack == "") and type(errObj) ~= "table" then
        stack = unsecret(debugstack and debugstack(3, 10, 0) or "")
    end

    -- Only show errors from our own addon (filter noise from other addons)
    if not IsEDMError(msg, stack) then return end

    -- Persist for the Debug tab's Error Log + the `errors` command.
    -- Last entry is kept in DC._lastError for the new `last` / `error last` cmd.
    local Utils = EDM.Utils
    local ts = date("%H:%M:%S")
    local system = (msg and msg:match("(EpicDamageMeter[^:]+:%d+)")) or "Runtime"
    DC._lastError = { time = ts, system = system, msg = msg, stack = stack, locals = locals, count = count }
    if Utils and Utils._errorLog then
        local log = Utils._errorLog
        log[#log + 1] = { time = ts, system = system, msg = msg, stack = stack }
        while #log > 200 do table.remove(log, 1) end
    end

    -- One-line summary in the console (count prefix if it repeated).
    local short = msg or "(no message)"
    if #short > 220 then short = short:sub(1, 220) .. "..." end
    DC:AddLine("ERROR", (count > 1 and (count .. "x ") or "") .. short)

    -- Show first 6 stack lines (was 3 — usually not enough to find the cause).
    if stack and stack ~= "" then
        local n = 0
        for line in stack:gmatch("[^\n]+") do
            n = n + 1
            if n > 6 then
                DC:AddLine("ERROR", "  ... (use /edm last for full trace)")
                break
            end
            -- Trim ANSI / leading whitespace
            DC:AddLine("ERROR", "  " .. line:gsub("^%s+", ""))
        end
    end
end

local function InstallErrorHook()
    if errorHookInstalled then return end
    errorHookInstalled = true

    -- Method 1: BugGrabber integration (best — gets full error objects)
    if BugGrabber and EventRegistry and EventRegistry.RegisterCallback then
        local ok = pcall(function()
            EventRegistry:RegisterCallback("BugGrabber.BugGrabbed", function(_, errObj)
                OnLuaError(errObj)
            end)
        end)
        if ok then return end
    end

    -- Method 2: Wrap the global error handler (fallback when no BugGrabber)
    local origHandler = geterrorhandler()
    seterrorhandler(function(msg)
        -- Fire our handler first
        pcall(OnLuaError, msg)
        -- Then call original
        if origHandler then return origHandler(msg) end
    end)
end

local hookLoader = CreateFrame("Frame")
hookLoader:RegisterEvent("PLAYER_LOGIN")
hookLoader:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    C_Timer.After(2, function()
        InstallHooks()
        InstallErrorHook()
    end)
end)
