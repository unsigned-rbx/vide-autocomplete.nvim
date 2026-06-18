-- Roblox API-dump data for Vide autocomplete.
--
-- Builds a `ClassName -> assignable members (Properties + Events)` table with the
-- full inheritance chain resolved, mirroring the behaviour of the VSCode
-- `vide-autocomplete` extension. The processed (slim) table is cached on disk so
-- startup is cheap; the raw dump is only fetched on demand.

local M = { classes = {}, loaded = false }

local API_DUMP_URL =
    "https://raw.githubusercontent.com/MaximumADHD/Roblox-Client-Tracker/roblox/API-Dump.json"
local ROOT_SUPERCLASS = "<<<ROOT>>>"

local function cache_dir()
    return vim.fs.normalize(vim.fn.stdpath("cache") .. "/vide-autocomplete")
end

local function cache_file()
    return cache_dir() .. "/members.json"
end

local function has_tag(tags, name)
    if not tags then
        return false
    end
    for _, t in ipairs(tags) do
        if t == name then
            return true
        end
    end
    return false
end

-- Only assignable members are useful as table keys inside `create "X" { ... }`.
local function should_include(member)
    local mt = member.MemberType
    if mt ~= "Property" and mt ~= "Event" then
        return false
    end
    local tags = member.Tags
    return not (has_tag(tags, "ReadOnly") or has_tag(tags, "Hidden") or has_tag(tags, "NotScriptable"))
end

local function slim_member(m)
    local entry = { name = m.Name, kind = m.MemberType, deprecated = has_tag(m.Tags, "Deprecated") }
    if m.MemberType == "Event" then
        local params = {}
        for _, p in ipairs(m.Parameters or {}) do
            params[#params + 1] = p.Name
        end
        entry.params = params
    else
        entry.value = (m.ValueType and m.ValueType.Name) or "unknown"
    end
    return entry
end

-- Resolve a class's members, with own members overriding inherited ones while
-- keeping the inherited ordering (matches a JS Map keyed by member name).
local function resolve(name, raw, memo)
    local cached = memo[name]
    if cached then
        return cached
    end
    local def = raw[name]
    if not def then
        memo[name] = {}
        return {}
    end

    local order, by_name = {}, {}
    local function put(entry)
        if not by_name[entry.name] then
            order[#order + 1] = entry.name
        end
        by_name[entry.name] = entry
    end

    if def.Superclass and def.Superclass ~= ROOT_SUPERCLASS and raw[def.Superclass] then
        for _, m in ipairs(resolve(def.Superclass, raw, memo)) do
            put(m)
        end
    end
    for _, m in ipairs(def.Members or {}) do
        if should_include(m) then
            put(slim_member(m))
        end
    end

    local result = {}
    for _, key in ipairs(order) do
        result[#result + 1] = by_name[key]
    end
    memo[name] = result
    return result
end

local function build_from_dump(json)
    local raw = {}
    for _, cls in ipairs(json.Classes or {}) do
        raw[cls.Name] = cls
    end
    local memo, classes = {}, {}
    for name in pairs(raw) do
        classes[name] = resolve(name, raw, memo)
    end
    return classes
end

local function write_cache(classes)
    local ok = pcall(vim.fn.mkdir, cache_dir(), "p")
    if not ok then
        return
    end
    local f = io.open(cache_file(), "w")
    if f then
        f:write(vim.json.encode(classes))
        f:close()
    end
end

-- Load the processed table from disk (cheap). Returns true on success.
function M.load_cache()
    local f = io.open(cache_file(), "r")
    if not f then
        return false
    end
    local content = f:read("*a")
    f:close()
    local ok, classes = pcall(vim.json.decode, content)
    if not ok or type(classes) ~= "table" then
        return false
    end
    M.classes = classes
    M.loaded = true
    return true
end

-- Download the raw API dump, rebuild the slim table, cache it. Async.
function M.update(opts)
    opts = opts or {}
    if M._updating then
        return
    end
    M._updating = true
    if opts.notify then
        vim.notify("Vide: downloading Roblox API dump…", vim.log.levels.INFO)
    end

    vim.system(
        { "curl", "-fsSL", API_DUMP_URL },
        { text = true },
        vim.schedule_wrap(function(out)
            M._updating = false
            if out.code ~= 0 then
                vim.notify(
                    "Vide: failed to download API dump (" .. (out.stderr or out.code) .. ")",
                    vim.log.levels.ERROR
                )
                return
            end
            local ok, json = pcall(vim.json.decode, out.stdout)
            if not ok then
                vim.notify("Vide: failed to parse API dump: " .. tostring(json), vim.log.levels.ERROR)
                return
            end
            M.classes = build_from_dump(json)
            M.loaded = true
            write_cache(M.classes)
            if opts.notify then
                vim.notify(
                    "Vide: API dump ready (" .. vim.tbl_count(M.classes) .. " classes)",
                    vim.log.levels.INFO
                )
            end
        end)
    )
end

-- Make sure data is available. Returns true if usable now; otherwise kicks off a
-- one-time background download and returns false (completions are empty until ready).
function M.ensure()
    if M.loaded then
        return true
    end
    if M.load_cache() then
        return true
    end
    M.update({ notify = true })
    return false
end

return M
