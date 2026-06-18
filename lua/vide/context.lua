-- Detects whether the cursor sits in a position where Vide `create` completions
-- apply, given the buffer text up to (and excluding) the cursor.
--
--   * a class-name string:   create "Fra|"        -> suggest class names
--   * a property key slot:   create "Frame" { |   -> suggest that class's members
--
-- Strings and comments are blanked out (offsets preserved) before brace/key
-- scanning so punctuation inside them can't confuse the lightweight parser.

local M = {}

-- A `create` call ending right before the cursor / brace, capturing the class
-- name. The leading `[^%w_]` guards against matching inside a longer identifier.
local CREATE_NAME = "create%s*%(?%s*['\"]([%w_]+)['\"]%s*%)?%s*$"
-- The cursor sitting inside the still-open class-name string (partial may be "").
local CREATE_PARTIAL = "create%s*%(?%s*['\"]([%w_]*)$"

local function match_create(text, pattern)
    return text:match("[^%w_]" .. pattern) or text:match("^" .. pattern)
end

--- Replace the contents of strings and comments with spaces, preserving every
--- offset and newline so the result lines up with the original text.
--- @param text string
--- @return string
function M.scrub(text)
    local n = #text
    local out = {}
    for i = 1, n do
        out[i] = text:sub(i, i)
    end
    local function erase(s, e)
        for k = s, math.min(e, n) do
            if out[k] ~= "\n" then
                out[k] = " "
            end
        end
    end

    local i = 1
    while i <= n do
        local ch = text:sub(i, i)

        -- Long-bracket string: [[ ... ]], [=[ ... ]=], etc.
        if ch == "[" then
            local j, eq = i + 1, 0
            while j <= n and text:sub(j, j) == "=" do
                eq, j = eq + 1, j + 1
            end
            if j <= n and text:sub(j, j) == "[" then
                local close = "]" .. string.rep("=", eq) .. "]"
                local e = text:find(close, j + 1, true)
                local stop = e and (e + #close - 1) or n
                erase(i, stop)
                i = stop + 1
                goto continue
            end
        end

        -- Comment: line `-- ...` or block `--[[ ... ]]` / `--[=[ ... ]=]`.
        if ch == "-" and text:sub(i + 1, i + 1) == "-" then
            if text:sub(i + 2, i + 2) == "[" then
                local k, eq = i + 3, 0
                while k <= n and text:sub(k, k) == "=" do
                    eq, k = eq + 1, k + 1
                end
                if k <= n and text:sub(k, k) == "[" then
                    local close = "]" .. string.rep("=", eq) .. "]"
                    local e = text:find(close, k + 1, true)
                    local stop = e and (e + #close - 1) or n
                    erase(i, stop)
                    i = stop + 1
                    goto continue
                end
            end
            local nl = text:find("\n", i, true)
            nl = nl and (nl - 1) or n
            erase(i, nl)
            i = nl + 1
            goto continue
        end

        -- Short string: "..." or '...'.
        if ch == '"' or ch == "'" then
            local quote = ch
            out[i] = " "
            local j = i + 1
            while j <= n and text:sub(j, j) ~= quote and text:sub(j, j) ~= "\n" do
                if text:sub(j, j) == "\\" and j + 1 <= n then
                    out[j] = " "
                    if text:sub(j + 1, j + 1) ~= "\n" then
                        out[j + 1] = " "
                    end
                    j = j + 2
                else
                    out[j] = " "
                    j = j + 1
                end
            end
            if j <= n and text:sub(j, j) == quote then
                out[j] = " "
                j = j + 1
            end
            i = j
            goto continue
        end

        i = i + 1
        ::continue::
    end

    return table.concat(out)
end

--- Cursor inside the class-name string of a `create` call. Returns the partial
--- class name already typed (possibly ""), or nil.
--- @param text string text up to the cursor
--- @return string|nil partial
function M.classname_context(text)
    return match_create(text, CREATE_PARTIAL)
end

--- Cursor at a key position inside the `{ ... }` table of a `create "Class" {`.
--- Returns the class name, or nil.
--- @param text string text up to the cursor
--- @return string|nil class
function M.create_context(text)
    local scrubbed = M.scrub(text)

    -- Walk back to the nearest unclosed `{`.
    local depth, brace = 0, nil
    for i = #scrubbed, 1, -1 do
        local ch = scrubbed:sub(i, i)
        if ch == "}" then
            depth = depth + 1
        elseif ch == "{" then
            if depth == 0 then
                brace = i
                break
            end
            depth = depth - 1
        end
    end
    if not brace then
        return nil
    end

    -- The brace is real source, so the text before it is too.
    local class = match_create(text:sub(1, brace - 1), CREATE_NAME)
    if not class then
        return nil
    end

    -- Key-position check: after the last top-level `,`/`;`, only whitespace and
    -- an in-progress identifier may sit before the cursor (rules out RHS values).
    local inside = scrubbed:sub(brace + 1)
    local inner, seg_start = 0, 1
    for i = 1, #inside do
        local ch = inside:sub(i, i)
        if ch == "{" or ch == "(" or ch == "[" then
            inner = inner + 1
        elseif ch == "}" or ch == ")" or ch == "]" then
            inner = inner - 1
        elseif (ch == "," or ch == ";") and inner == 0 then
            seg_start = i + 1
        end
    end
    if not inside:sub(seg_start):match("^%s*[%w_]*$") then
        return nil
    end

    return class
end

return M
