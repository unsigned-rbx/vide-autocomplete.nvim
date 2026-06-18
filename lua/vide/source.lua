-- A blink.cmp source that completes Roblox instance properties/events inside
-- Vide's `create "ClassName" { ... }` declarative tables, and class names inside
-- the `create "..."` string itself.
--
-- Register it from the blink spec:
--   sources.default   = { ..., "vide" }
--   sources.providers = { vide = { name = "Vide", module = "vide.source" } }

local data = require("vide.data")
local ctx = require("vide.context")

local source = {}

local SNIPPET = vim.lsp.protocol.InsertTextFormat.Snippet
local PLAIN = vim.lsp.protocol.InsertTextFormat.PlainText
-- Resolved lazily so the module can load before blink, if ever.
local function kinds()
    return require("blink.cmp.types").CompletionItemKind
end

local function setup_once()
    if source._setup then
        return
    end
    source._setup = true
    -- Warm the cache when the source is first instantiated. The :VideUpdateApiDump
    -- command is registered eagerly in plugin/vide-autocomplete.lua.
    data.ensure()
end

function source.new()
    setup_once()
    return setmetatable({}, { __index = source })
end

function source:enabled()
    local ft = vim.bo.filetype
    return ft == "luau" or ft == "lua"
end

-- The class-name string is entered via a quote, so trigger on quotes too.
function source:get_trigger_characters()
    return { '"', "'" }
end

local function event_snippet(m)
    local args = {}
    for idx, name in ipairs(m.params or {}) do
        args[#args + 1] = string.format("${%d:%s}", idx, name)
    end
    return string.format("%s = function(%s)\n\t$0\nend", m.name, table.concat(args, ", "))
end

local function member_item(m)
    local is_event = m.kind == "Event"
    local detail = is_event and ("(event) " .. m.name)
        or string.format("(property) %s: %s", m.name, m.value or "unknown")
    local item = {
        label = m.name,
        kind = is_event and kinds().Event or kinds().Property,
        insertTextFormat = SNIPPET,
        insertText = is_event and event_snippet(m) or (m.name .. " = $0"),
        detail = detail,
        sortText = "0_" .. m.name,
    }
    if m.deprecated then
        item.tags = { 1 } -- LSP CompletionItemTag.Deprecated
    end
    return item
end

local function class_item(name, partial, row, col)
    return {
        label = name,
        kind = kinds().Class,
        insertTextFormat = PLAIN,
        insertText = name,
        detail = "(class) " .. name,
        -- Replace the partial already typed inside the string so blink filters cleanly.
        textEdit = {
            newText = name,
            range = {
                start = { line = row - 1, character = col - #partial },
                ["end"] = { line = row - 1, character = col },
            },
        },
    }
end

function source:get_completions(_, callback)
    local function done(items)
        callback({ is_incomplete_forward = false, is_incomplete_backward = false, items = items or {} })
    end

    if not data.ensure() then
        return done({})
    end

    local row, col = unpack(vim.api.nvim_win_get_cursor(0))
    local before = table.concat(vim.api.nvim_buf_get_text(0, 0, 0, row - 1, col, {}), "\n")

    -- Inside the create class-name string -> class names take priority.
    local partial = ctx.classname_context(before)
    if partial then
        local items = {}
        for name in pairs(data.classes) do
            items[#items + 1] = class_item(name, partial, row, col)
        end
        return done(items)
    end

    -- At a key slot inside `create "Class" { ... }` -> that class's members.
    local class = ctx.create_context(before)
    if not class then
        return done({})
    end
    local members = data.classes[class]
    if not members then
        return done({})
    end
    local items = {}
    for _, m in ipairs(members) do
        items[#items + 1] = member_item(m)
    end
    return done(items)
end

return source
