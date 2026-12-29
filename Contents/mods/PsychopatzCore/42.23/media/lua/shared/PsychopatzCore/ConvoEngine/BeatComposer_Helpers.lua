-- Pure formatting, hashing, token rendering, and env-hook helpers for BeatComposer.
-- Cohesive internal slice loaded by BeatComposer.lua. Kahlua2-safe Lua 5.1.

return function(Composer)
    function Composer.Trim(value)
        if value == nil then return "" end
        local text = tostring(value)
        text = string.gsub(text, "^%s+", "")
        text = string.gsub(text, "%s+$", "")
        text = string.gsub(text, "%s+", " ")
        return text
    end

    function Composer.Hash(value)
        local hash = 5381
        local source = tostring(value or "")
        local len = #source
        for index = 1, len do
            hash = (hash * 33 + string.byte(source, index)) % 2147483647
        end
        return hash
    end

    function Composer.MixHash(hash)
        local lo = hash % 65536
        local hi = math.floor(hash / 65536)
        local mixed = (lo * 40503 + hi * 25937 + 1013904223) % 2147483647
        return (mixed * 16807) % 2147483647
    end

    function Composer.RollPercent(seed, salt)
        return Composer.MixHash(Composer.Hash(tostring(salt) .. ":" .. tostring(seed))) % 100
    end

    function Composer.ShouldEmit(seed, salt, percent)
        percent = tonumber(percent) or 0
        if percent <= 0 then return false end
        if percent >= 100 then return true end
        return Composer.RollPercent(seed, salt) < percent
    end

    function Composer.RenderTokens(template, tokens)
        if type(template) ~= "string" or template == "" then return "" end
        local out = string.gsub(template, "{([%w_%.]+)}", function(key)
            local val = tokens and tokens[key] or nil
            if val == nil then return "" end
            return tostring(val)
        end)
        out = Composer.Trim(out)
        out = string.gsub(out, "([^%.])%.%.([^%.])", "%1.%2")
        out = string.gsub(out, "%s+([%.,!%?])", "%1")
        return out
    end

    function Composer.EnsureSentence(clause)
        clause = Composer.Trim(clause)
        if clause == "" then return "" end
        local last = string.sub(clause, -1)
        if last ~= "." and last ~= "!" and last ~= "?" then return clause .. "." end
        return clause
    end

    function Composer.JoinClauses(clauses)
        local parts = {}
        for i = 1, #clauses do
            local c = Composer.EnsureSentence(clauses[i])
            if c ~= "" then parts[#parts + 1] = c end
        end
        return table.concat(parts, " ")
    end

    function Composer.StanceToSocialStyle(stance)
        if stance == "positive" then return "warm" end
        if stance == "negative" then return "hostile" end
        return "neutral"
    end

    function Composer.PickEnvHookTopic(ctx)
        if type(ctx) ~= "table" then return nil end
        if ctx.injured == true then return "injured" end
        if ctx.foggy == true then return "fog" end
        if ctx.raining == true then return "rain" end
        if ctx.cold == true then return "cold" end
        if ctx.isNightOrDusk == true then return "night" end
        if ctx.tired == true then return "tired" end
        return nil
    end
end
