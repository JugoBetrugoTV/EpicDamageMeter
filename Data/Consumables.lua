--[[
    EpicDamageMeter - Consumables
    What counts as food and as a flask, for the Group Check.

    Three ways to recognise one, because no table of spell ids covers a whole
    game: ids that are known, a name rule for the food buff every client calls
    "Well Fed", and a name rule for flasks (their names all open with the same
    word). The name rules read their words out of the game itself -- they take
    the localised name of spells that are known to be that kind and use what
    those names share -- so they hold in every language without a translation
    table. A short built-in table is the fallback when the anchor spells do not
    exist on a client.
]]

local ADDON_NAME, EDM = ...

local D = {}
EDM.Consumables = D

-- Food. [spellId] = true, or { [statValue] = tier } when the buff's strength
-- (aura.points) tells the tier apart.
D.food = {
    -- Wrath of the Lich King
    [57367] = true, [57294] = true, [57365] = true, [57360] = true,
    [57358] = true, [57356] = true, [57334] = true, [57332] = true,
    [57329] = true, [57327] = true, [57325] = true, [57291] = true,
    [57288] = true, [57286] = true, [57139] = true, [57111] = true,
    -- Dragonflight: single stat (220) and two stats (130)
    [382145] = { [220] = 1 }, [382146] = { [220] = 1 },
    [382149] = { [220] = 1 }, [382150] = { [220] = 1 },
    [382152] = { [130] = 1 }, [382153] = { [130] = 1 },
    [382154] = { [130] = 1 }, [382155] = { [130] = 1 },
    [382156] = { [130] = 1 }, [382157] = { [130] = 1 },
    -- Midnight
    [457173] = true, [457174] = true,
}

-- Flasks and phials. [spellId] = true, or { [statValue] = tier }.
D.flask = {
    -- Wrath of the Lich King
    [46377] = true, [46376] = true, [54213] = true, [46379] = true, [53899] = true,
    -- Dragonflight phials
    [371354] = { [131] = 1, [151] = 2, [174] = 3 },
    [370652] = { [470] = 1, [541] = 2, [622] = 3 },
    [371172] = { [236] = 1, [257] = 2, [279] = 3 },
    [371204] = { [8125] = 1, [9344] = 2, [10746] = 3 },
    [371036] = { [-4] = 1, [-5] = 2, [-6] = 3 },
    [374000] = { [690] = 1, [752] = 2, [814] = 3 },
    [371386] = { [432] = 1, [497] = 2, [572] = 3 },
    [373257] = { [3949] = 1, [4603] = 2, [5365] = 3 },
    [393700] = { [32] = 1, [38] = 2, [45] = 3 },
    [393717] = { [32] = 1, [38] = 2, [45] = 3 },
    [371186] = { [473] = 1, [515] = 2, [558] = 3 },
    [393714] = { [32] = 1, [38] = 2, [45] = 3 },
    [371339] = { [476] = 1, [519] = 2, [562] = 3 },
    -- The War Within / Midnight
    [431973] = true, [431972] = true, [431971] = true, [431974] = true,
    [432021] = true, [432473] = true,
}

-- Spells known to be "Well Fed" / flasks / eating, used to learn the localised
-- words. Any that do not exist on the running client simply resolve to nothing.
D.wellFedAnchors = { 382145, 382146, 382149, 382150, 57367, 57294, 57365, 57360 }
D.flaskAnchors   = { 431971, 431972, 431973, 431974, 46377, 46376, 46379, 54213, 53899 }
D.eatingAnchors  = { 257428, 433, 430 }

-- Fallback when no anchor resolves (classic-era clients carry few of them).
-- Best effort: a wrong word here only means no match, never an error.
D.fallbackWellFed = {
    enUS = "Well Fed", deDE = "Gut gef\195\188ttert", esES = "Bien alimentado",
    esMX = "Bien alimentado", itIT = "Ben nutrito", frFR = "Bien nourri",
    ptBR = "Bem alimentado", ruRU = "\208\161\209\139\209\130\208\190\209\129\209\130\209\140",
    zhCN = "\232\191\155\233\163\159\229\133\133\229\136\134", zhTW = "\229\133\133\229\136\134\233\128\178\233\163\159",
}

local function spellName(id)
    if C_Spell and C_Spell.GetSpellName then
        local ok, n = pcall(C_Spell.GetSpellName, id)
        if ok and type(n) == "string" and n ~= "" then return n end
    end
    if GetSpellInfo then
        local ok, n = pcall(GetSpellInfo, id)
        if ok and type(n) == "string" and n ~= "" then return n end
    end
    return nil
end

local function plain(v)
    return v ~= nil and not (issecretvalue and issecretvalue(v))
end

-- The word a list of names agrees on: the first word shared by at least two.
local function sharedFirstWord(names)
    local seen, best = {}, nil
    for _, n in ipairs(names) do
        local w = n:match("^(%S+)")
        if w and #w >= 3 then
            seen[w] = (seen[w] or 0) + 1
            if seen[w] >= 2 and not best then best = w end
        end
    end
    return best
end

-- The name that at least two anchors share (their localised "Well Fed").
local function sharedName(names)
    local seen = {}
    for _, n in ipairs(names) do
        seen[n] = (seen[n] or 0) + 1
        if seen[n] >= 2 then return n end
    end
    return nil
end

-- Built once, on first use: the game's spell data is not guaranteed to be
-- there when this file loads.
function D:Learn()
    if self._learned then return end
    self._learned = true

    local names = {}
    for _, id in ipairs(self.wellFedAnchors) do
        local n = spellName(id)
        if n then names[#names + 1] = n end
    end
    self.wellFedName = sharedName(names)
        or self.fallbackWellFed[GetLocale and GetLocale() or "enUS"]

    -- Languages without spaces between words have no "first word": the flask
    -- rule is for the others, the id table covers the rest.
    local cjk = EDM.Constants and EDM.Constants.FONT_IS_CJK
    if not cjk then
        names = {}
        for _, id in ipairs(self.flaskAnchors) do
            local n = spellName(id)
            if n then names[#names + 1] = n end
        end
        self.flaskWord = sharedFirstWord(names)
    end

    self.eatingNames = {}
    for _, id in ipairs(self.eatingAnchors) do
        local n = spellName(id)
        if n then self.eatingNames[n] = true end
    end
end

-- The tier of a buff, and whether it is a real one (the entry carried a tier
-- table) rather than a default of 1 for "known, strength not told apart".
local function tierFrom(entry, points)
    if type(entry) ~= "table" then return 1, false end
    if type(points) == "table" and not (issecrettable and issecrettable(points)) then
        for i = 1, #points do
            local p = points[i]
            if plain(p) and entry[p] then return entry[p], true end
        end
    end
    return 1, false
end

-- Classify one helpful aura. Returns kind ("food" | "flask" | "eating" | nil),
-- its tier, and whether that tier is a real one. Callers pass plain values only.
function D:Classify(spellId, name, points)
    self:Learn()
    if spellId then
        local f = self.flask[spellId]
        if f then
            local tier, ranked = tierFrom(f, points)
            return "flask", tier, ranked
        end
        local fd = self.food[spellId]
        if fd then
            local tier, ranked = tierFrom(fd, points)
            return "food", tier, ranked
        end
    end
    if type(name) == "string" then
        if self.wellFedName and name == self.wellFedName then return "food", 1, false end
        if self.eatingNames[name] then return "eating", 0, false end
        local w = self.flaskWord
        if w and name:sub(1, #w) == w then return "flask", 1, false end
    end
    return nil
end
