-- Minimal pure-Lua 5.1 JSON codec (Kahlua2-safe, zero dependencies).
local json = {}

local function escape_str(s)
    s = tostring(s)
    s = s:gsub("\\", "\\\\")
         :gsub('"', '\\"')
         :gsub("\b", "\\b")
         :gsub("\f", "\\f")
         :gsub("\n", "\\n")
         :gsub("\r", "\\r")
         :gsub("\t", "\\t")
    return '"' .. s .. '"'
end

local function is_array(t)
    local count, max_i = 0, 0
    for k, _ in pairs(t) do
        if type(k) ~= "number" or k < 1 or math.floor(k) ~= k then
            return false, 0
        end
        count = count + 1
        if k > max_i then max_i = k end
    end
    return count == max_i, max_i
end

function json.encode(val, depth)
    depth = (depth or 0) + 1
    if depth > 24 then return "null" end
    local tv = type(val)
    if val == nil then return "null" end
    if tv == "boolean" then return val and "true" or "false" end
    if tv == "number" then
        if val ~= val or val == math.huge or val == -math.huge then return "null" end
        return tostring(val)
    end
    if tv == "string" then return escape_str(val) end
    if tv == "table" then
        local arr, max_i = is_array(val)
        local parts = {}
        if arr then
            for i = 1, max_i do parts[i] = json.encode(val[i], depth) end
            return "[" .. table.concat(parts, ",") .. "]"
        end
        local keys = {}
        for k, _ in pairs(val) do
            if type(k) == "string" or type(k) == "number" then keys[#keys + 1] = k end
        end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        for i = 1, #keys do
            local k = keys[i]
            parts[i] = escape_str(tostring(k)) .. ":" .. json.encode(val[k], depth)
        end
        return "{" .. table.concat(parts, ",") .. "}"
    end
    return escape_str(tostring(val))
end

local function skip_ws(s, i)
    local _, j = s:find("^[ \t\r\n]*", i)
    return (j or (i - 1)) + 1
end

local decode_val

local function decode_str(s, i)
    i = i + 1
    local out = {}
    local n = #s
    while i <= n do
        local c = s:sub(i, i)
        if c == '"' then return table.concat(out), i + 1 end
        if c == "\\" then
            i = i + 1
            local e = s:sub(i, i)
            if e == '"' or e == "\\" or e == "/" then out[#out + 1] = e
            elseif e == "n" then out[#out + 1] = "\n"
            elseif e == "r" then out[#out + 1] = "\r"
            elseif e == "t" then out[#out + 1] = "\t"
            elseif e == "b" then out[#out + 1] = "\b"
            elseif e == "f" then out[#out + 1] = "\f"
            elseif e == "u" then
                local hex = s:sub(i + 1, i + 4)
                local cp = tonumber(hex, 16) or 63
                out[#out + 1] = (cp < 128) and string.char(cp) or "?"
                i = i + 4
            end
        else
            out[#out + 1] = c
        end
        i = i + 1
    end
    error("unterminated json string")
end

local function decode_num(s, i)
    local _, j = s:find("^-?%d+%.?%d*[eE]?[+-]?%d*", i)
    if not j then error("invalid json number at " .. tostring(i)) end
    return tonumber(s:sub(i, j)), j + 1
end

local function decode_arr(s, i)
    i = skip_ws(s, i + 1)
    local out = {}
    if s:sub(i, i) == "]" then return out, i + 1 end
    while true do
        local v
        v, i = decode_val(s, i)
        out[#out + 1] = v
        i = skip_ws(s, i)
        local c = s:sub(i, i)
        if c == "]" then return out, i + 1 end
        if c ~= "," then error("expected ',' or ']' at " .. tostring(i)) end
        i = skip_ws(s, i + 1)
    end
end

local function decode_obj(s, i)
    i = skip_ws(s, i + 1)
    local out = {}
    if s:sub(i, i) == "}" then return out, i + 1 end
    while true do
        if s:sub(i, i) ~= '"' then error("expected string key at " .. tostring(i)) end
        local k
        k, i = decode_str(s, i)
        i = skip_ws(s, i)
        if s:sub(i, i) ~= ":" then error("expected ':' at " .. tostring(i)) end
        local v
        v, i = decode_val(s, skip_ws(s, i + 1))
        out[k] = v
        i = skip_ws(s, i)
        local c = s:sub(i, i)
        if c == "}" then return out, i + 1 end
        if c ~= "," then error("expected ',' or '}' at " .. tostring(i)) end
        i = skip_ws(s, i + 1)
    end
end

decode_val = function(s, i)
    i = skip_ws(s, i)
    local c = s:sub(i, i)
    if c == '"' then return decode_str(s, i) end
    if c == "{" then return decode_obj(s, i) end
    if c == "[" then return decode_arr(s, i) end
    if c == "t" and s:sub(i, i + 3) == "true" then return true, i + 4 end
    if c == "f" and s:sub(i, i + 4) == "false" then return false, i + 5 end
    if c == "n" and s:sub(i, i + 3) == "null" then return nil, i + 4 end
    if c == "-" or c:match("%d") then return decode_num(s, i) end
    error("unexpected json char '" .. c .. "' at " .. tostring(i))
end

function json.decode(s)
    local v, _ = decode_val(tostring(s or ""), 1)
    return v
end

return json
