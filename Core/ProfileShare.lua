--[[
    EpicDamageMeter - ProfileShare
    Export a profile as one line of text and import such a text again.

    The text is   EDM1:<checksum>:<base64 of the data>   . The data is a small
    table (addon version, profile name, the settings), written in a plain
    length-prefixed format by this file and read back by this file's own
    parser: nothing in an imported text is ever executed as Lua.

    What is taken over on import is checked against the addon's own defaults:
      - a key the defaults know must have the same kind of value (number,
        text, yes/no, table), otherwise it is skipped;
      - a key the defaults do not know is accepted inside a known section when
        it is a plain value (some switches are only created once they are used),
        and at the top level only for the few sections made that way;
      - text values are cut at 120 characters, numbers must be real numbers,
        tables are limited in depth and in total size.
    Window positions, the arena history and the addon's internal flags (names
    starting with an underscore) are neither exported nor imported.
]]

local ADDON_NAME, EDM = ...

local PS = {}
EDM.ProfileShare = PS

local MAX_TEXT   = 120000      -- characters of the whole text
local MAX_DEPTH  = 6
local MAX_NODES  = 5000
local MAX_STRING = 120
local PREFIX     = "EDM1"

-- Top-level sections that exist without being in the defaults.
local FREE_TOP = { skin = "string", tools = "table" }

local floor = math.floor

-- ── Text encoding ───────────────────────────────────────────────────────────

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local B64_INDEX = {}
for i = 1, 64 do B64_INDEX[B64:sub(i, i)] = i - 1 end

local function b64encode(s)
    local out = {}
    for i = 1, #s, 3 do
        local a, b, c = s:byte(i, i + 2)
        local n = a * 65536 + (b or 0) * 256 + (c or 0)
        local c1 = floor(n / 262144) % 64
        local c2 = floor(n / 4096) % 64
        local c3 = floor(n / 64) % 64
        local c4 = n % 64
        out[#out + 1] = B64:sub(c1 + 1, c1 + 1) .. B64:sub(c2 + 1, c2 + 1)
            .. (b and B64:sub(c3 + 1, c3 + 1) or "=") .. (c and B64:sub(c4 + 1, c4 + 1) or "=")
    end
    return table.concat(out)
end

local function b64decode(s)
    s = s:gsub("[%s]", "")
    if #s % 4 ~= 0 then return nil end
    local out = {}
    for i = 1, #s, 4 do
        local q = { s:sub(i, i), s:sub(i + 1, i + 1), s:sub(i + 2, i + 2), s:sub(i + 3, i + 3) }
        local v1, v2 = B64_INDEX[q[1]], B64_INDEX[q[2]]
        local v3, v4 = B64_INDEX[q[3]], B64_INDEX[q[4]]
        if not v1 or not v2 then return nil end
        if q[3] == "=" then
            if q[4] ~= "=" or i + 3 ~= #s then return nil end
            local n = v1 * 262144 + v2 * 4096
            out[#out + 1] = string.char(floor(n / 65536) % 256)
        elseif q[4] == "=" then
            if not v3 or i + 3 ~= #s then return nil end
            local n = v1 * 262144 + v2 * 4096 + v3 * 64
            out[#out + 1] = string.char(floor(n / 65536) % 256, floor(n / 256) % 256)
        else
            if not v3 or not v4 then return nil end
            local n = v1 * 262144 + v2 * 4096 + v3 * 64 + v4
            out[#out + 1] = string.char(floor(n / 65536) % 256, floor(n / 256) % 256, n % 256)
        end
    end
    return table.concat(out)
end

local function checksum(s)
    local a, b = 1, 0
    for i = 1, #s do
        a = (a + s:byte(i)) % 65521
        b = (b + a) % 65521
    end
    return string.format("%08x", b * 65536 + a)
end

-- ── Serialising ─────────────────────────────────────────────────────────────

local function keyOrder(a, b)
    local ta, tb = type(a), type(b)
    if ta ~= tb then return ta == "number" end
    return a < b
end

local function write(buf, v, depth)
    local t = type(v)
    if t == "number" then
        buf[#buf + 1] = "n" .. string.format("%.14g", v) .. ";"
    elseif t == "boolean" then
        buf[#buf + 1] = v and "t" or "f"
    elseif t == "string" then
        buf[#buf + 1] = "s" .. #v .. ":" .. v
    elseif t == "table" then
        if depth > MAX_DEPTH then error("too deep") end
        buf[#buf + 1] = "{"
        local keys = {}
        for k in pairs(v) do
            local kt = type(k)
            if kt == "string" or kt == "number" then keys[#keys + 1] = k end
        end
        table.sort(keys, keyOrder)
        for _, k in ipairs(keys) do
            write(buf, k, depth + 1)
            write(buf, v[k], depth + 1)
        end
        buf[#buf + 1] = "}"
    else
        error("unsupported value")
    end
end

-- Reader. `st` carries the text, the position and the node count.
local function read(st, depth)
    if depth > MAX_DEPTH + 1 then error("too deep") end
    st.nodes = st.nodes + 1
    if st.nodes > MAX_NODES * 2 then error("too large") end
    local s, i = st.s, st.i
    local c = s:sub(i, i)
    if c == "n" then
        local j = s:find(";", i, true)
        if not j or j - i > 40 then error("bad number") end
        local n = tonumber(s:sub(i + 1, j - 1))
        if not n or n ~= n or n == math.huge or n == -math.huge then error("bad number") end
        st.i = j + 1
        return n
    elseif c == "t" then
        st.i = i + 1
        return true
    elseif c == "f" then
        st.i = i + 1
        return false
    elseif c == "s" then
        local j = s:find(":", i, true)
        if not j or j - i > 8 then error("bad string") end
        local len = tonumber(s:sub(i + 1, j - 1))
        if not len or len < 0 or len ~= floor(len) or j + len > #s then error("bad string") end
        st.i = j + len + 1
        return s:sub(j + 1, j + len)
    elseif c == "{" then
        st.i = i + 1
        local t = {}
        while true do
            if st.s:sub(st.i, st.i) == "}" then
                st.i = st.i + 1
                return t
            end
            if st.i > #st.s then error("unterminated table") end
            local k = read(st, depth + 1)
            if type(k) ~= "string" and type(k) ~= "number" then error("bad key") end
            t[k] = read(st, depth + 1)
        end
    end
    error("unexpected character")
end

-- ── Export ──────────────────────────────────────────────────────────────────

local function excluded(path, k)
    if type(k) == "string" and k:sub(1, 1) == "_" then return true end
    if path == "" and k == "arenaHistory" then return true end
    if path == "tools" and k == "pos" then return true end
    return false
end

local function copyOut(src, path, counter)
    local out = {}
    for k, v in pairs(src) do
        if not excluded(path, k) then
            local t = type(v)
            if t == "table" then
                out[k] = copyOut(v, path == "" and tostring(k) or (path .. "." .. tostring(k)), counter)
            elseif t == "number" then
                if v == v and v ~= math.huge and v ~= -math.huge then out[k] = v; counter.n = counter.n + 1 end
            elseif t == "boolean" or t == "string" then
                out[k] = v; counter.n = counter.n + 1
            end
        end
    end
    return out
end

-- Returns the text and the number of settings in it, or nil and a reason.
function PS:Export()
    local db = EDM.db
    local profile = db and db.profile
    if not profile then return nil, "no profile" end
    local counter = { n = 0 }
    local name = db.GetCurrentProfile and db:GetCurrentProfile() or "Default"
    local payload = {
        v = (EDM.Constants and EDM.Constants.VERSION) or "?",
        n = name,
        d = copyOut(profile, "", counter),
    }
    local text, err = self:Encode(payload)
    if not text then return nil, err end
    return text, counter.n
end

-- A payload table as text (also what the checks build their cases with).
function PS:Encode(payload)
    local buf = {}
    local ok, err = pcall(write, buf, payload, 0)
    if not ok then return nil, tostring(err) end
    local data = table.concat(buf)
    local text = PREFIX .. ":" .. checksum(data) .. ":" .. b64encode(data)
    if #text > MAX_TEXT then return nil, "too long" end
    return text
end

-- ── Import ──────────────────────────────────────────────────────────────────

local function plainKind(v)
    local t = type(v)
    return t == "number" or t == "string" or t == "boolean"
end

-- Merge `src` (untrusted) into `dst`, guided by `ref` (the defaults at this
-- level, or nil where the level has no reference).
local function merge(dst, src, ref, path, depth, stats)
    if depth > MAX_DEPTH then stats.skipped = stats.skipped + 1; return end
    for k, v in pairs(src) do
        local kt = type(k)
        if (kt ~= "string" and kt ~= "number") or excluded(path, k) then
            stats.skipped = stats.skipped + 1
        else
            local rv = ref and ref[k]
            local vt = type(v)
            local known = rv ~= nil
            local allowed
            if known then
                allowed = (type(rv) == vt)
            elseif path == "" then
                allowed = (FREE_TOP[k] == vt)
            else
                -- inside a known section (ref ~= nil) or a free one: plain values
                -- and small tables are fine
                allowed = plainKind(v) or vt == "table"
            end
            if vt == "number" and not (v == v and v ~= math.huge and v ~= -math.huge) then allowed = false end
            if vt == "string" and #v > MAX_STRING then allowed = false end

            if not allowed then
                stats.skipped = stats.skipped + 1
            elseif vt == "table" then
                stats.nodes = stats.nodes + 1
                if stats.nodes > MAX_NODES then
                    stats.skipped = stats.skipped + 1
                else
                    if type(dst[k]) ~= "table" then dst[k] = {} end
                    local sub = path == "" and tostring(k) or (path .. "." .. tostring(k))
                    merge(dst[k], v, type(rv) == "table" and rv or nil, sub, depth + 1, stats)
                end
            else
                stats.nodes = stats.nodes + 1
                if stats.nodes > MAX_NODES then
                    stats.skipped = stats.skipped + 1
                else
                    dst[k] = v
                    stats.applied = stats.applied + 1
                end
            end
        end
    end
end

-- Decode and validate a text into its payload table, or nil and a reason key.
function PS:Decode(text)
    if type(text) ~= "string" then return nil, "empty" end
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil, "empty" end
    if #text > MAX_TEXT then return nil, "long" end
    local sum, body = text:match("^" .. PREFIX .. ":(%x%x%x%x%x%x%x%x):([%w%+/=%s]+)$")
    if not sum then return nil, "format" end
    local data = b64decode(body)
    if not data then return nil, "damaged" end
    if checksum(data) ~= sum then return nil, "damaged" end
    local st = { s = data, i = 1, nodes = 0 }
    local ok, payload = pcall(read, st, 0)
    if not ok or type(payload) ~= "table" or type(payload.d) ~= "table" then return nil, "damaged" end
    return payload
end

-- Applies a text to `target` (default: the active profile). Returns true and a
-- table { applied, skipped, version, from } or false and a reason key.
function PS:Import(text, target)
    local payload, why = self:Decode(text)
    if not payload then return false, why end
    target = target or (EDM.db and EDM.db.profile)
    if not target then return false, "no profile" end

    local C = EDM.Constants
    local ref = C and C.DEFAULT_SETTINGS and C.DEFAULT_SETTINGS.profile
    local stats = { applied = 0, skipped = 0, nodes = 0 }
    local ok, err = pcall(merge, target, payload.d, ref, "", 0, stats)
    if not ok then return false, "damaged" end
    return true, {
        applied = stats.applied, skipped = stats.skipped,
        version = type(payload.v) == "string" and payload.v:sub(1, 20) or "?",
        from = type(payload.n) == "string" and payload.n:sub(1, 40) or "?",
    }
end

-- After the values are in: make the live windows follow them.
function PS:Refresh()
    local p = EDM.db and EDM.db.profile
    if p and _G.EpicDamageMeter_ApplyLocale then
        local code = p.language
        if not code or code == "auto" then code = GetLocale and GetLocale() or "enUS" end
        pcall(_G.EpicDamageMeter_ApplyLocale, code)
    end
    -- Retail's pet merge is always on, whatever a text from another client says.
    if p and p.combat and EDM.useMeterAPI then p.combat.mergePlayerPets = true end
    -- Name the skin as current WITHOUT Skins:Set: that would rewrite the bar,
    -- font and colour settings to the skin's own and undo what was just imported.
    if EDM.Skins and p and type(p.skin) == "string" and EDM.Skins.list and EDM.Skins.list[p.skin] then
        EDM.Skins.current = p.skin
    end
    if EDM.UI and EDM.UI.ApplySettings then pcall(EDM.UI.ApplySettings, EDM.UI) end
    if EDM.UI and EDM.UI.Refresh then pcall(EDM.UI.Refresh, EDM.UI) end
end
