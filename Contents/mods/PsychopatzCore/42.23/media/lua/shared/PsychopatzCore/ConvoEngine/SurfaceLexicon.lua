-- SurfaceLexicon: Core-owned, tone-locked compositional {lex.*} expander.
-- Promoted from PNC/ConvoEngine/Lexicon.lua (S3) so Core, ProjectHoomans, and
-- DynamicTrading share one lean surface-realization engine.
-- Features:
--   * Tone-locked lookup across voiceRegister + feelingFamily + role
--   * O(1) bounded ring-buffer anti-repeat LRU (MAX_HISTORY = 256)
--   * Bounded recursion (MAX_DEPTH = 2)
--   * English article polish ("a <vowel>" -> "an <vowel>")
--   * Pure Kahlua2-safe Lua 5.1 (PC_Util.sort with static comparator)

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local SurfaceLexicon = PsychopatzCore.ConvoEngine.SurfaceLexicon or {}
PsychopatzCore.ConvoEngine.SurfaceLexicon = SurfaceLexicon

SurfaceLexicon.VERSION = 1
SurfaceLexicon.MAX_DEPTH = 2
SurfaceLexicon.MAX_HISTORY = 256
SurfaceLexicon.MAX_SLOTS_PER_LINE = 3
SurfaceLexicon.Packs = SurfaceLexicon.Packs or {}
SurfaceLexicon._history = SurfaceLexicon._history or {}
SurfaceLexicon._historyOrder = SurfaceLexicon._historyOrder or {}
SurfaceLexicon._historyHead = tonumber(SurfaceLexicon._historyHead) or 1
SurfaceLexicon._historyCount = tonumber(SurfaceLexicon._historyCount) or 0

local function hashText(text)
    local h = 2166136261
    local s = tostring(text or "")
    for i = 1, #s do
        h = ((h * 31) + string.byte(s, i)) % 2147483647
    end
    return h
end

local function countKeys(tbl)
    if type(tbl) ~= "table" then return 0 end
    local n = 0
    for _ in pairs(tbl) do n = n + 1 end
    return n
end

local function matchesWhen(when, ctx)
    if type(when) ~= "table" then return true, 0 end
    if type(ctx) ~= "table" then return false, 0 end
    local spec = 0
    for k, expected in pairs(when) do
        local actual = ctx[k]
        if type(expected) == "boolean" then
            if (actual == true) ~= expected then return false, 0 end
        elseif tostring(actual or "") ~= tostring(expected) then
            return false, 0
        end
        spec = spec + 1
    end
    return true, spec
end

local function entryScoreCmp(a, b)
    if a._maxScore ~= b._maxScore then return a._maxScore > b._maxScore end
    return a._idx < b._idx
end

function SurfaceLexicon.Register(lang, key, entries)
    lang = string.upper(tostring(lang or "EN"))
    key = tostring(key or "")
    if key == "" or type(entries) ~= "table" or #entries == 0 then return false end
    SurfaceLexicon.Packs[lang] = SurfaceLexicon.Packs[lang] or {}
    local normalized = {}
    for i = 1, #entries do
        local e = entries[i]
        if type(e) == "table" and type(e.words) == "table" and #e.words > 0 then
            local pri = tonumber(e.priority) or 6
            local kc = countKeys(e.when)
            normalized[#normalized + 1] = {
                when = e.when,
                priority = pri,
                words = e.words,
                _maxScore = pri * 100 + kc,
                _idx = i,
            }
        end
    end
    if #normalized == 0 then return false end
    PC_Util.sort(normalized, entryScoreCmp)
    SurfaceLexicon.Packs[lang][key] = normalized
    return true
end

function SurfaceLexicon.Extend(lang, key, entries)
    lang = string.upper(tostring(lang or "EN"))
    key = tostring(key or "")
    if key == "" or type(entries) ~= "table" or #entries == 0 then return false end
    local pack = SurfaceLexicon.Packs[lang]
    local existing = type(pack) == "table" and pack[key] or nil
    if type(existing) ~= "table" or #existing == 0 then
        return SurfaceLexicon.Register(lang, key, entries)
    end
    local merged = {}
    for i = 1, #existing do merged[i] = existing[i] end
    local baseCount = #merged
    local added = 0
    for i = 1, #entries do
        local e = entries[i]
        if type(e) == "table" and type(e.words) == "table" and #e.words > 0 then
            local pri = tonumber(e.priority) or 6
            local kc = countKeys(e.when)
            added = added + 1
            merged[#merged + 1] = {
                when = e.when,
                priority = pri,
                words = e.words,
                _maxScore = pri * 100 + kc,
                _idx = baseCount + added,
            }
        end
    end
    if added == 0 then return false end
    PC_Util.sort(merged, entryScoreCmp)
    SurfaceLexicon.Packs[lang][key] = merged
    return true
end

local function resolveActiveLanguage(explicit)
    if explicit ~= nil and tostring(explicit) ~= "" then
        return string.upper(tostring(explicit))
    end
    local dlg = PsychopatzCore.ConvoEngine.Dialogue
    if type(dlg) == "table" and type(dlg.ActiveLanguage) == "function" then
        return dlg.ActiveLanguage()
    end
    return "EN"
end

function SurfaceLexicon.Has(key, lang)
    local k = tostring(key or "")
    local reqLang = resolveActiveLanguage(lang)
    local pack = SurfaceLexicon.Packs[reqLang]
    if type(pack) == "table" and pack[k] ~= nil then return true end
    return type(SurfaceLexicon.Packs.EN) == "table" and SurfaceLexicon.Packs.EN[k] ~= nil
end

function SurfaceLexicon.ListKeys(lang)
    local reqLang = resolveActiveLanguage(lang)
    local pack = SurfaceLexicon.Packs[reqLang] or SurfaceLexicon.Packs.EN
    local out = {}
    if type(pack) == "table" then
        for k in pairs(pack) do out[#out + 1] = k end
    end
    PC_Util.sort(out, function(a, b) return a < b end)
    return out
end

function SurfaceLexicon.Stats()
    local langs, keys, entries, words = 0, 0, 0, 0
    for _, pack in pairs(SurfaceLexicon.Packs) do
        if type(pack) == "table" then
            langs = langs + 1
            for _, list in pairs(pack) do
                if type(list) == "table" then
                    keys = keys + 1
                    entries = entries + #list
                    for i = 1, #list do
                        words = words + #(list[i].words or {})
                    end
                end
            end
        end
    end
    return { languages = langs, keys = keys, entries = entries, words = words }
end

local function recordHistory(hKey, wordIndex)
    local cap = SurfaceLexicon.MAX_HISTORY
    if SurfaceLexicon._history[hKey] == nil then
        local order = SurfaceLexicon._historyOrder
        local count = SurfaceLexicon._historyCount
        local head = SurfaceLexicon._historyHead
        if count >= cap then
            local oldest = order[head]
            if oldest ~= nil then SurfaceLexicon._history[oldest] = nil end
            order[head] = hKey
            SurfaceLexicon._historyHead = (head % cap) + 1
        else
            local slot = ((head + count - 1) % cap) + 1
            order[slot] = hKey
            SurfaceLexicon._historyCount = count + 1
        end
    end
    SurfaceLexicon._history[hKey] = wordIndex
end

-- Build tone-locked context view so every {lex.*} slot in one line aligns.
local function toneLockedContext(ctx)
    if type(ctx) ~= "table" then return {} end
    return {
        npcID = ctx.npcID or ctx.actorID,
        voiceRegister = ctx.voiceRegister,
        profanityStyle = ctx.profanityStyle,
        warmth = ctx.warmth,
        verbosity = ctx.verbosity,
        feelingFamily = ctx.feelingFamily,
        feeling = ctx.feeling,
        role = ctx.role or ctx.roleID or ctx.actorRole,
        stance = ctx.stance,
        mood = ctx.mood,
        channel = ctx.channel,
    }
end

function SurfaceLexicon.Pick(key, context, salt, lang)
    local k = tostring(key or "")
    -- Strip optional "lex." prefix so callers may pass either "lex.ack" or "ack".
    if string.sub(k, 1, 4) == "lex." then k = string.sub(k, 5) end
    local reqLang = resolveActiveLanguage(lang)
    local pack = SurfaceLexicon.Packs[reqLang]
    local entries = (type(pack) == "table" and pack[k])
        or (type(SurfaceLexicon.Packs.EN) == "table" and SurfaceLexicon.Packs.EN[k])
        or nil
    if type(entries) ~= "table" then return nil end

    local bestScore = nil
    local pool = nil
    for i = 1, #entries do
        local e = entries[i]
        if bestScore ~= nil and e._maxScore < bestScore then break end
        local ok, spec = matchesWhen(e.when, context)
        if ok then
            local score = e.priority * 100 + spec
            if bestScore == nil or score > bestScore then
                bestScore = score
                pool = {}
                for w = 1, #e.words do pool[#pool + 1] = e.words[w] end
            elseif score == bestScore then
                for w = 1, #e.words do pool[#pool + 1] = e.words[w] end
            end
        end
    end
    if not pool or #pool == 0 then return nil end

    local npcID = type(context) == "table" and tostring(context.npcID or context.actorID or "") or ""
    local hKey = npcID .. "|" .. k
    local idx = (hashText(tostring(salt or "") .. "|" .. hKey) % #pool) + 1
    if #pool > 1 and SurfaceLexicon._history[hKey] == idx then
        idx = (idx % #pool) + 1
    end
    recordHistory(hKey, idx)
    return pool[idx]
end

local AN_EXCEPTIONS_KEEP_A = {
    one = true, once = true, unit = true, uniform = true, unique = true,
    union = true, university = true, useful = true, usual = true,
}

local AN_EXCEPTIONS_USE_AN = {
    hour = true, hours = true, honest = true, honor = true, heir = true,
}

function SurfaceLexicon.PolishArticles(text)
    if type(text) ~= "string" or text == "" then return text end
    local out = string.gsub(text, "(%f[%a][Aa])%s+([A-Za-z][A-Za-z']*)", function(art, word)
        local low = string.lower(word)
        if AN_EXCEPTIONS_KEEP_A[low] then return art .. " " .. word end
        local first = string.sub(low, 1, 1)
        local needsAn = AN_EXCEPTIONS_USE_AN[low]
            or first == "a" or first == "e" or first == "i" or first == "o" or first == "u"
        if not needsAn then return art .. " " .. word end
        return (art == "A" and "An " or "an ") .. word
    end)
    return out
end

function SurfaceLexicon.CountSlots(text)
    if type(text) ~= "string" or not string.find(text, "{lex.", 1, true) then return 0 end
    local n = 0
    for _ in string.gmatch(text, "{lex%.[^}]+}") do n = n + 1 end
    return n
end

local function expandPass(text, lockedCtx, lang, salt, depth)
    if depth > SurfaceLexicon.MAX_DEPTH or not string.find(text, "{lex.", 1, true) then
        return text
    end
    local changed = false
    local out = string.gsub(text, "{(lex%.[^}]+)}", function(expr)
        local key, filter = string.match(expr, "^([^|]+)|?(.*)$")
        if not key or key == "" then return "{" .. expr .. "}" end
        local val = SurfaceLexicon.Pick(key, lockedCtx, tostring(salt or "") .. ":" .. tostring(depth), lang)
        if val == nil then return "{" .. expr .. "}" end
        changed = true
        if string.find(val, "{lex.", 1, true) and depth < SurfaceLexicon.MAX_DEPTH then
            val = expandPass(val, lockedCtx, lang, salt, depth + 1)
        end
        if filter == "cap" then
            val = string.upper(string.sub(val, 1, 1)) .. string.sub(val, 2)
        elseif filter == "lower" then
            val = string.lower(val)
        end
        return val
    end)
    if changed and depth < SurfaceLexicon.MAX_DEPTH and string.find(out, "{lex.", 1, true) then
        return expandPass(out, lockedCtx, lang, salt, depth + 1)
    end
    return out
end

function SurfaceLexicon.Expand(text, context, _tokens, opts)
    local out = tostring(text or "")
    if out == "" or not string.find(out, "{lex.", 1, true) then
        return out
    end
    opts = type(opts) == "table" and opts or {}
    local lang = resolveActiveLanguage(opts.language)
    local salt = opts.salt or (type(context) == "table" and context.eventRef) or ""
    local lockedCtx = toneLockedContext(context)
    out = expandPass(out, lockedCtx, lang, salt, 1)
    out = SurfaceLexicon.PolishArticles(out)
    -- Clean accidental double spaces created by empty expansions.
    out = string.gsub(out, "  +", " ")
    out = string.gsub(out, "%s+([,%.%!%?])", "%1")
    return out
end

function SurfaceLexicon.ResetHistory()
    SurfaceLexicon._history = {}
    SurfaceLexicon._historyOrder = {}
    SurfaceLexicon._historyHead = 1
    SurfaceLexicon._historyCount = 0
    return true
end

return SurfaceLexicon
